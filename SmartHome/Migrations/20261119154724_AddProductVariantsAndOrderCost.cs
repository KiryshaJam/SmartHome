using Microsoft.EntityFrameworkCore.Migrations;
#nullable disable
namespace SmartHome.Migrations;

public partial class AddProductVariantsAndOrderCost : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        foreach (var file in new[] { "product_variants.sql", "product_variants_upgrade.sql", "order_configuration.sql" })
        {
            using var reader = new StreamReader(typeof(AddProductVariantsAndOrderCost).Assembly.GetManifestResourceStream($"SmartHome.Sql.{file}")!);
            migrationBuilder.Sql(reader.ReadToEnd());
        }
    }
    protected override void Down(MigrationBuilder migrationBuilder) => throw new NotSupportedException("Откат удаляет исполнения и расчёты заказов. Восстановите согласованную резервную копию.");
}
