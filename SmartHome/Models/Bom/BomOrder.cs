using System.ComponentModel.DataAnnotations;

namespace SmartHome.Models.Bom;

public class BomOrder
{
    public int Id { get; set; }
    [MaxLength(128)] public string Number { get; set; } = "";
    public DateOnly Date { get; set; }
    [MaxLength(256)] public string Customer { get; set; } = "";
    [MaxLength(256)] public string ContactPerson { get; set; } = "";
    [MaxLength(256)] public string ContactDetails { get; set; } = "";
    public DateOnly? DueDate { get; set; }
    [MaxLength(16)] public string Status { get; set; } = "Draft";
    public DateTime? AgreedAt { get; set; }
    public int UpdateToken { get; set; } = 1;
    public List<BomOrderLine> Lines { get; set; } = [];
}
