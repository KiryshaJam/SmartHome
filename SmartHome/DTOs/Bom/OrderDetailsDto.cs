namespace SmartHome.DTOs.Bom;

public record OrderSummaryDto(int Id, string Number, DateOnly Date, int UpdateToken, string Customer = "", string ContactPerson = "",
    string ContactDetails = "", DateOnly? DueDate = null, string Status = "Draft", DateTime? AgreedAt = null);
public record OrderDetailsDto(OrderSummaryDto Order, List<OrderLine> Lines);
