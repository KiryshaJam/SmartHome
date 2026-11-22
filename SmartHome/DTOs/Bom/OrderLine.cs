namespace SmartHome.DTOs.Bom;

public record OrderLine(int? VariantId, decimal Quantity, int ProductId = 0, int? RouteSettingId = null, string CostMethod = "None",
    string? ProductName = null, string? ProductShortName = null, string? UnitName = null,
    decimal? MaterialCost = null, decimal? LaborCost = null, decimal? TotalCost = null, decimal? Minutes = null,
    DateTime? CalculatedAt = null, List<SpecParameter>? Parameters = null);
