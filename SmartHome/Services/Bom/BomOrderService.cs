using Microsoft.EntityFrameworkCore;
using SmartHome.Data;
using SmartHome.DTOs.Bom;
using SmartHome.Models;
using SmartHome.Models.Bom;
using SmartHome.Models.Routes;
using SmartHome.Services.Routes;
using System.Text.Json;

namespace SmartHome.Services.Bom;

public sealed class BomOrderService(AppDbContext db)
{
    private static OrderSummaryDto Summary(BomOrder x) => new(x.Id, x.Number, x.Date, x.UpdateToken,
        x.Customer, x.ContactPerson, x.ContactDetails, x.DueDate, x.Status, x.AgreedAt);

    public async Task<List<OrderSummaryDto>> List() => (await db.Set<BomOrder>().AsNoTracking().OrderByDescending(x => x.Id).ToListAsync()).Select(Summary).ToList();

    public async Task<OrderDetailsDto?> Get(int id)
    {
        var order = await db.Set<BomOrder>().AsNoTracking().Include(x => x.Lines).SingleOrDefaultAsync(x => x.Id == id);
        return order == null ? null : await Response(order);
    }

    private async Task<OrderDetailsDto> Response(BomOrder order)
    {
        List<OrderLine> lines = [];
        foreach (var x in order.Lines.OrderBy(x => x.SortOrder))
            lines.Add(new(x.ConfiguredRevisionId, x.Quantity, x.ProductId, x.RouteSettingId, x.CostMethod,
                x.ProductName, x.ProductShortName, x.UnitName, x.MaterialCost, x.LaborCost, x.TotalCost, x.Minutes,
                x.CalculatedAt, await new BomService(db).Parameters(x.ProductId)));
        return new(Summary(order), lines);
    }

    private async Task<BomOrder> Editable(int id, int? token)
    {
        var order = await db.Set<BomOrder>().Include(x => x.Lines).SingleOrDefaultAsync(x => x.Id == id)
            ?? throw new ArgumentException("Заказ не найден.");
        if (order.UpdateToken != token) throw new InvalidOperationException("Заказ уже изменён. Обновите страницу.");
        if (order.Status != "Draft") throw new ArgumentException("Согласованный заказ защищён. Верните его в черновик.");
        return order;
    }

    public async Task<OrderDetailsDto> Save(int? id, OrderWrite input)
    {
        var errors = new Dictionary<string, string[]>();
        if (string.IsNullOrWhiteSpace(input.Number) || input.Number.Length > 128) errors["number"] = ["Укажите номер заказа длиной до 128 символов."];
        if (input.Date == default) errors["date"] = ["Укажите дату заказа."];
        if (input.Lines.Count == 0 || input.Lines.Count > 500) errors["lines"] = ["Добавьте от 1 до 500 позиций."];
        if (input.Customer.Length > 256) errors["customer"] = ["Допустимо не больше 256 символов."];
        if (input.ContactPerson.Length > 256) errors["contactPerson"] = ["Допустимо не больше 256 символов."];
        if (input.ContactDetails.Length > 256) errors["contactDetails"] = ["Допустимо не больше 256 символов."];
        if (input.DueDate < input.Date) errors["dueDate"] = ["Срок изготовления не может быть раньше даты заказа."];
        for (var i = 0; i < input.Lines.Count; i++)
        {
            var line = input.Lines[i];
            void Error(string field, string message) => errors[$"lines[{i}].{field}"] = [message];
            if (line.Quantity <= 0 || line.Quantity > 1_000_000_000) Error("quantity", "Количество должно быть больше нуля и не больше 1000000000.");
            var productId = line.ProductId;
            if (productId == 0 && line.VariantId != null)
                productId = await db.Set<ProductVariant>().Where(x => x.ConfiguredRevisionId == line.VariantId).Select(x => x.ProductId).SingleOrDefaultAsync();
            var product = await db.Products.AsNoTracking().SingleOrDefaultAsync(x => x.Id == productId);
            if (product == null) Error("productId", "Выберите изделие.");
            if (product?.Kind == ProductKind.Configurable) Error("productId", "Создайте исполнение типового изделия.");
            var variant = await db.Set<ProductVariant>().AsNoTracking().SingleOrDefaultAsync(x => x.ProductId == productId);
            if (variant != null && line.VariantId != null && line.VariantId != variant.ConfiguredRevisionId) Error("variantId", "BOM другого исполнения.");
            var revision = variant?.ConfiguredRevisionId ?? line.VariantId;
            var target = variant?.BaseProductId ?? productId;
            if (revision != null && !await db.Set<BomRevision>().AnyAsync(x => x.Id == revision && x.ProductId == target && x.IsConfigured && x.IsFinalized)) Error("variantId", "Выберите готовый BOM этого изделия.");
            if (line.CostMethod is not ("Purchase" or "Route")) Error("costMethod", "Выберите способ калькуляции: закупка по цене изделия или по маршруту.");
            if (line.CostMethod != "Route" && line.RouteSettingId != null) Error("costMethod", "Для выбранного способа калькуляции маршрут не используется.");
            if (line.CostMethod == "Route" && line.RouteSettingId == null) Error("routeSettingId", "Выберите маршрут.");
            if (line.RouteSettingId != null && !await db.Set<TechRouteSetting>().AnyAsync(x => x.Id == line.RouteSettingId && x.ProductId == target && x.RevisionId == revision && x.Kind != "template")) Error("routeSettingId", "Маршрут не соответствует изделию и BOM.");
        }
        if (errors.Count != 0)
        {
            var exception = new ArgumentException("Исправьте отмеченные поля.");
            exception.Data["errors"] = errors;
            throw exception;
        }
        var order = id == null ? new BomOrder { Number = input.Number.Trim(), Date = input.Date } : await Editable(id.Value, input.ExpectedUpdateToken);
        if (id == null && input.ExpectedUpdateToken != null) throw new ArgumentException("Неверный токен нового заказа.");
        if (order.Number != input.Number.Trim() || order.Date != input.Date) throw new ArgumentException("Номер и дата заказа зафиксированы.");
        List<BomOrderLine> replacement = [];
        foreach (var line in input.Lines)
        {
            if (line.Quantity <= 0 || line.Quantity > 1_000_000_000) throw new ArgumentException("Количество заказа вне диапазона (0; 1000000000].");
            var productId = line.ProductId;
            // Older clients identify an existing catalog variant through its ready BOM.
            if (productId == 0 && line.VariantId != null)
                productId = await db.Set<ProductVariant>().Where(x => x.ConfiguredRevisionId == line.VariantId).Select(x => x.ProductId).SingleOrDefaultAsync();
            var product = await db.Products.AsNoTracking().Include(x => x.ClassNode).ThenInclude(x => x.MeasureUnit).SingleOrDefaultAsync(x => x.Id == productId)
                ?? throw new ArgumentException("Выберите изделие.");
            if (product.Kind == ProductKind.Configurable) throw new ArgumentException("Типовое изделие нельзя добавить напрямую. Создайте исполнение.");
            var variant = await db.Set<ProductVariant>().AsNoTracking().SingleOrDefaultAsync(x => x.ProductId == productId);
            var revisionId = variant?.ConfiguredRevisionId ?? line.VariantId;
            if (variant != null && line.VariantId != null && line.VariantId != variant.ConfiguredRevisionId) throw new ArgumentException("BOM другого исполнения.");
            var target = variant?.BaseProductId ?? productId;
            if (revisionId != null && !await db.Set<BomRevision>().AnyAsync(x => x.Id == revisionId && x.ProductId == target && x.IsConfigured && x.IsFinalized))
                throw new ArgumentException("Выберите готовый BOM этого изделия.");
            if (line.CostMethod is not ("Purchase" or "Route") || (line.CostMethod == "Route") != (line.RouteSettingId != null))
                throw new ArgumentException("Выберите способ калькуляции и соответствующий маршрут.");
            if (line.RouteSettingId != null && !await db.Set<TechRouteSetting>().AnyAsync(x => x.Id == line.RouteSettingId && x.ProductId == target && x.RevisionId == revisionId && x.Kind != "template"))
                throw new ArgumentException("Маршрут не соответствует изделию и готовому BOM.");
            var previous = order.Lines.SingleOrDefault(x => x.SortOrder == replacement.Count);
            var same = previous != null && previous.ProductId == productId && previous.Quantity == line.Quantity && previous.ConfiguredRevisionId == revisionId && previous.RouteSettingId == line.RouteSettingId && previous.CostMethod == line.CostMethod;
            replacement.Add(new BomOrderLine { SortOrder = replacement.Count, ProductId = productId, ConfiguredRevisionId = revisionId, Quantity = line.Quantity,
                RouteSettingId = line.RouteSettingId, CostMethod = line.CostMethod,
                ProductName = same ? previous!.ProductName : product.Name, ProductShortName = same ? previous!.ProductShortName : product.ShortName,
                UnitName = same ? previous!.UnitName : product.ClassNode.MeasureUnit?.ShortName ?? "",
                MaterialCost = same ? previous!.MaterialCost : null, LaborCost = same ? previous!.LaborCost : null,
                TotalCost = same ? previous!.TotalCost : null, Minutes = same ? previous!.Minutes : null,
                UnitPrice = same ? previous!.UnitPrice : null, CalculatedAt = same ? previous!.CalculatedAt : null });
        }
        if (id == null) db.Add(order);
        else
        {
            // The controller owns the transaction and catalog lock; validation precedes replacement.
            db.RemoveRange(order.Lines); await db.SaveChangesAsync(); order.Lines.Clear(); order.UpdateToken++;
        }
        order.Customer = input.Customer.Trim(); order.ContactPerson = input.ContactPerson.Trim(); order.ContactDetails = input.ContactDetails.Trim(); order.DueDate = input.DueDate;
        order.Lines = replacement;
        await db.SaveChangesAsync();
        return await Response(order);
    }

    public async Task<OrderDetailsDto> Calculate(int id, int token)
    {
        var order = await Editable(id, token);
        var errors = new Dictionary<string, string[]>();
        foreach (var line in order.Lines)
        {
            try
            {
                line.MaterialCost = line.LaborCost = line.TotalCost = line.Minutes = line.UnitPrice = null;
                line.CalculatedAt = DateTime.UtcNow;
                if (line.CostMethod == "Purchase")
                {
                    line.UnitPrice = await db.Products.Where(x => x.Id == line.ProductId).Select(x => x.PurchasePrice).SingleAsync();
                    line.MaterialCost = line.UnitPrice * line.Quantity;
                    line.LaborCost = line.Minutes = 0;
                    line.TotalCost = line.MaterialCost;
                }
                else if (line.CostMethod == "Route" && line.RouteSettingId is int routeId)
                {
                    var result = JsonSerializer.SerializeToElement(await new RouteService(db).Calculate(routeId, line.Quantity, null));
                    decimal? Value(string key) => result.GetProperty(key).ValueKind == JsonValueKind.Null ? null : result.GetProperty(key).GetDecimal();
                    line.MaterialCost = Value("materialCost"); line.LaborCost = Value("laborCost"); line.TotalCost = Value("total"); line.Minutes = Value("minutes");
                }
            }
            catch (Exception e) when (e is ArgumentException or InvalidOperationException)
            {
                errors[$"lines[{line.SortOrder}]"] = [e.Message];
            }
        }
        if (errors.Count != 0)
        {
            var exception = new ArgumentException("Не удалось рассчитать отмеченные позиции.");
            exception.Data["errors"] = errors;
            throw exception;
        }
        order.UpdateToken++;
        await db.SaveChangesAsync();
        return await Response(order);
    }

    public async Task<OrderDetailsDto> SetStatus(int id, int token, bool agree)
    {
        var order = await db.Set<BomOrder>().Include(x => x.Lines).SingleOrDefaultAsync(x => x.Id == id) ?? throw new ArgumentException("Заказ не найден.");
        if (order.UpdateToken != token) throw new InvalidOperationException("Заказ уже изменён. Обновите страницу.");
        if (order.Status != (agree ? "Draft" : "Agreed")) throw new ArgumentException("Неверный переход статуса заказа.");
        order.Status = agree ? "Agreed" : "Draft"; order.AgreedAt = agree ? DateTime.UtcNow : null; order.UpdateToken++;
        await db.SaveChangesAsync();
        await db.Entry(order).ReloadAsync();
        return await Response(order);
    }
}
