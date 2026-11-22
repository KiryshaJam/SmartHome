namespace SmartHome.DTOs.Bom;

public record OrderWrite(string Number, DateOnly Date, int? ExpectedUpdateToken, List<OrderLine> Lines,
    string Customer = "", string ContactPerson = "", string ContactDetails = "", DateOnly? DueDate = null);
public record OrderCommand(int ExpectedUpdateToken);
