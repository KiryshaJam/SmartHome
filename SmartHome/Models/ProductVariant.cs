namespace SmartHome.Models;

public class ProductVariant
{
    public int ProductId { get; set; }
    public int BaseProductId { get; set; }
    public int? ConfiguredRevisionId { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}
