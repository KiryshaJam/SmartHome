using System.ComponentModel.DataAnnotations;

namespace SmartHome.Models.Bom;

public class BomOrderLine
{
    public int OrderId { get; set; }
    public int SortOrder { get; set; }
    public int ProductId { get; set; }
    public int? ConfiguredRevisionId { get; set; }
    public int? RouteSettingId { get; set; }
    [MaxLength(16)] public string CostMethod { get; set; } = "None";
    [MaxLength(256)] public string ProductName { get; set; } = "";
    [MaxLength(128)] public string ProductShortName { get; set; } = "";
    [MaxLength(128)] public string UnitName { get; set; } = "";
    public decimal? MaterialCost { get; set; }
    public decimal? LaborCost { get; set; }
    public decimal? TotalCost { get; set; }
    public decimal? Minutes { get; set; }
    public decimal? UnitPrice { get; set; }
    public DateTime? CalculatedAt { get; set; }
    public decimal Quantity { get; set; }
}
