using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Npgsql;
using NpgsqlTypes;
using SmartHome.Bom;
using SmartHome.DTOs.Bom;
using SmartHome.Models;

namespace SmartHome.Services.Bom;

public sealed partial class BomService
{
    private static void CheckGroups(List<List<ConfigurationPredicate>> groups, List<SpecParameter> parameters)
    {
        if (groups.Count is < 1 or > 100 || groups.Any(group => group == null || group.Count is < 1 or > 100))
            throw new ArgumentException("Укажите от 1 до 100 групп и от 1 до 100 предикатов в каждой.");
        var definitions = parameters.ToDictionary(p => p.DefinitionId);
        foreach (var predicate in groups.SelectMany(group => group))
        {
            if (predicate == null) throw new ArgumentException("Укажите предикат условия.");
            if (!definitions.TryGetValue(predicate.DefinitionId, out var parameter))
                throw new ArgumentException("Параметр условия отсутствует в версии спецификации.");
            if (predicate.Operator is not ("=" or "!=" or "<" or "<=" or ">" or ">=") ||
                parameter.Type is 3 or 5 && predicate.Operator is not ("=" or "!="))
                throw new ArgumentException("Оператор недопустим для типа параметра.");
            if (predicate.Value.ValueKind is JsonValueKind.Undefined or JsonValueKind.Null)
                throw new ArgumentException($"Укажите значение предиката для параметра {parameter.Name}.");
            ValidateType(parameter, Typed(parameter, predicate.Value));
        }
    }

    private static NpgsqlParameter JsonArgument<T>(string name, T value) =>
        new(name, NpgsqlDbType.Jsonb) { Value = BomJson.Encode(value) };

    private Task<bool> Matches(int functionId, Dictionary<string, JsonElement> values) =>
        Scalar<bool>("SELECT bom_configuration_matches(@id,@values)",
            new NpgsqlParameter("id", functionId), JsonArgument("values", values));

    public async Task<ResolvedNode> Resolve(int revisionId, Dictionary<string, JsonElement> supplied)
    {
        if (!await Scalar<bool>("SELECT bom_configuration_sql_supported(@id)", new NpgsqlParameter("id", revisionId)))
            return await ResolveCompatible(revisionId, supplied);
        var tree = await Scalar<string>("SELECT bom_resolve_configuration(@id,@values)::text",
            new NpgsqlParameter("id", revisionId), JsonArgument("values", supplied));
        return BomJson.Decode<ResolvedNode>(tree);
    }

    public async Task<object> Preview(VariantWrite input, bool includeTotals = true)
    {
        var revision = await Revision(input.RevisionId);
        var kind = await db.Products.Where(p => p.Id == revision.ProductId).Select(p => p.Kind).SingleAsync();
        var values = input.Values;
        if (kind == ProductKind.Configurable)
        {
            var config = await ConfigParameters(revision.ProductId);
            values = await CatalogBomValues(revision, config, WithCatalogDefaults(config, values));
        }
        else if (values.Count != 0)
            throw new ArgumentException("У обычного изделия нет пользовательской конфигурации.");

        var tree = await Resolve(revision.Id, values);
        if (!includeTotals) return tree;
        var totals = await Scalar<string>("""
            SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.name,t.unit_id,t.product_id),'[]'::jsonb)::text
            FROM bom_configuration_totals(@tree) t
            """, JsonArgument("tree", tree));
        using var json = JsonDocument.Parse(totals);
        return new { tree, totals = json.RootElement.Clone() };
    }
}
