using System.ComponentModel.DataAnnotations;

namespace SmartHome.DTOs;

public class CreateClassParameterDto
{
    public bool IsConfiguration { get; set; }

    [Required]
    public int ParameterDefinitionId { get; set; }

    public int? ParameterGroupId { get; set; }

    public int SortOrder { get; set; }

    public bool IsRequired { get; set; }

    public decimal? MinNumberValue { get; set; }

    public decimal? MaxNumberValue { get; set; }
}