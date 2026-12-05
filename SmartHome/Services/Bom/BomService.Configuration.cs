using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Npgsql;
using NpgsqlTypes;
using SmartHome.DTOs.Bom;
using SmartHome.Models;

namespace SmartHome.Services.Bom;

public sealed partial class BomService
{
    public async Task<List<SpecParameter>> ConfigParameters(int productId)
    {
        if (!await db.Products.AnyAsync(x => x.Id == productId && x.Kind == ProductKind.Configurable))
            throw new ArgumentException("Выберите типовое изделие с конфигуратором.");
        var definitions = await db.ClassParameters.FromSqlInterpolated($"SELECT * FROM get_config_params({productId})")
            .Select(x => x.ParameterDefinitionId).ToListAsync();
        var revision = await Latest(productId);
        var document = revision == null ? null : await Effective(revision);
        var groups = document?.ConfigurationRejections.SelectMany(r => r.Groups).ToList() ?? [];
        return (await Parameters(productId)).Where(x => definitions.Contains(x.DefinitionId))
            .Select(p =>
            {
                var spec = document?.Parameters.SingleOrDefault(x => x.DefinitionId == p.DefinitionId);
                return p with
                {
                    Required = p.Required || spec?.Required == true,
                    Min = spec?.Min is decimal min ? p.Min is decimal ownMin ? Math.Max(min, ownMin) : min : p.Min,
                    Max = spec?.Max is decimal max ? p.Max is decimal ownMax ? Math.Min(max, ownMax) : max : p.Max,
                    EnumIds = spec != null && p.Type == 5 ? p.EnumIds.Intersect(spec.EnumIds).ToArray() : p.EnumIds,
                    ForbiddenGroups = groups
                };
            }).ToList();
    }

    public async Task<ProductVariant> CreateCatalogVariant(int productId, Dictionary<string, JsonElement> supplied, string? name, int? revisionId = null)
    {
        var config = await ConfigParameters(productId);
        var values = WithCatalogDefaults(config, supplied);
        var r = revisionId.HasValue ? await Revision(revisionId.Value) : await Latest(productId);
        int? configuredId = null;
        if (r != null)
        {
            if (r.ProductId != productId) throw new ArgumentException("Спецификация другого изделия.");
            var bomValues = await CatalogBomValues(r, config, values);
            var tree = await Resolve(r.Id, bomValues);
            configuredId = await Scalar<int>("SELECT bom_create_variant(@revision,@name,@snapshot)",
                new NpgsqlParameter("revision", r.Id), new NpgsqlParameter("name", (name ?? "Исполнение").Trim()),
                new NpgsqlParameter("snapshot", NpgsqlDbType.Jsonb) { Value = SmartHome.Bom.BomJson.Encode(tree) });
        }
        var id = await Scalar<int>("SELECT create_variant(@base,@values,@bom,@name)",
            new NpgsqlParameter("base", productId), new NpgsqlParameter("values", NpgsqlDbType.Jsonb) { Value = JsonSerializer.Serialize(values) },
            new NpgsqlParameter("bom", NpgsqlDbType.Integer) { Value = (object?)configuredId ?? DBNull.Value },
            new NpgsqlParameter("name", NpgsqlDbType.Text) { Value = (object?)name ?? DBNull.Value });
        return await db.Set<ProductVariant>().AsNoTracking().SingleAsync(x => x.ProductId == id);
    }

    private static Dictionary<string, JsonElement> WithCatalogDefaults(List<SpecParameter> config, Dictionary<string, JsonElement> supplied)
    {
        if (supplied.Keys.Any(key => !config.Any(p => p.Key == key))) throw new ArgumentException("Неизвестный или неконфигурационный параметр.");
        var values = supplied.ToDictionary();
        foreach (var p in config)
            if (!values.ContainsKey(p.Key) && p.Default is { } value && value.ValueKind != JsonValueKind.Null) values[p.Key] = value;
        foreach (var p in config)
        {
            if (!values.TryGetValue(p.Key, out var value) || value.ValueKind == JsonValueKind.Null)
            {
                if (p.Required) throw new ArgumentException($"Заполните обязательный параметр {p.Name} ({p.Key}).");
                continue;
            }
            var typed = Typed(p, value);
            ValidateType(p, typed);
            if (typed is decimal n && (p.Min is decimal min && n < min || p.Max is decimal max && n > max || p.Type == 5 && !p.EnumIds.Contains((int)n)))
                throw new ArgumentException($"Значение параметра {p.Name} ({p.Key}) вне допустимого диапазона или перечисления.");
        }
        return values;
    }

    private async Task<Dictionary<string, JsonElement>> CatalogBomValues(RevisionDto r, List<SpecParameter> config,
        Dictionary<string, JsonElement> values)
    {
        var doc = await Effective(r);
        var catalog = await Parameters(r.ProductId);
        foreach (var p in config)
        {
            var spec = doc.Parameters.SingleOrDefault(x => x.DefinitionId == p.DefinitionId);
            if (spec == null || spec.Type != p.Type || doc.Calculations.ContainsKey(p.Key))
                throw new ArgumentException($"Параметр {p.Name} не согласован с исходной спецификацией или является вычисляемым.");
        }
        var bomValues = values.ToDictionary();
        foreach (var p in doc.Parameters.Where(x => !config.Any(c => c.DefinitionId == x.DefinitionId) && !doc.Calculations.ContainsKey(x.Key)))
        {
            var value = catalog.SingleOrDefault(x => x.DefinitionId == p.DefinitionId)?.Default;
            if (value is { } actual && actual.ValueKind != JsonValueKind.Null) bomValues[p.Key] = actual;
        }
        return bomValues;
    }
}
