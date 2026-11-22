namespace SmartHome.DTOs;

public class ProductDto
{
    public decimal? PurchasePrice { get; set; }
    public int? UnitId { get; set; }

    public int Id { get; set; }
    public SmartHome.Models.ProductKind Kind { get; set; }
    public int? BaseProductId { get; set; }
    public int? ConfiguredRevisionId { get; set; }

    public string Name { get; set; } = null!;
    public string ShortName { get; set; } = null!;
    public int ClassNodeId { get; set; }
    public string ClassNodeName { get; set; } = null!;
}