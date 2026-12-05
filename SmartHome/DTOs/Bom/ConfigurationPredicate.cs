using System.Text.Json;

namespace SmartHome.DTOs.Bom;

public sealed record ConfigurationPredicate(int DefinitionId, string Operator, JsonElement Value);

public sealed record ConfigurationRejection(string Message, List<List<ConfigurationPredicate>> Groups, int? FunctionId = null);
