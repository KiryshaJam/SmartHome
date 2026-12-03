using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
using SmartHome.Data;

namespace SmartHome.Migrations;

[DbContext(typeof(AppDbContext))]
[Migration("20261130090000_AddBomConfigurationFunctions")]
public sealed class AddBomConfigurationFunctions : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        using var stream = typeof(AddBomConfigurationFunctions).Assembly
            .GetManifestResourceStream("SmartHome.Sql.bom_configuration.sql")
            ?? throw new InvalidOperationException("SQL конфигурации спецификации отсутствует.");
        using var reader = new StreamReader(stream);
        migrationBuilder.Sql(reader.ReadToEnd());
    }

    protected override void Down(MigrationBuilder migrationBuilder) => migrationBuilder.Sql("""
        DROP FUNCTION bom_configuration_totals(jsonb);
        DROP FUNCTION bom_resolve_configuration(int,jsonb);
        DROP FUNCTION bom_resolve_configuration_node(int,jsonb,int[],int);
        DROP FUNCTION bom_configuration_sql_supported(int);
        DROP FUNCTION bom_configuration_matches(int,jsonb);
        DROP FUNCTION bom_validate_revision(int);
        ALTER FUNCTION bom_validate_revision_v7(int) RENAME TO bom_validate_revision;
        DROP FUNCTION bom_read_document(int);
        ALTER FUNCTION bom_read_document_v7(int) RENAME TO bom_read_document;
        DROP FUNCTION bom_import_positions(int,jsonb);
        ALTER FUNCTION bom_import_positions_v7(int,jsonb) RENAME TO bom_import_positions;
        DROP FUNCTION bom_configuration_add(int,jsonb,text);
        DROP FUNCTION bom_configuration_groups(int);
        DROP FUNCTION bom_configuration_value(bom_parameter,jsonb);
        ALTER TABLE bom_position DROP COLUMN "ConfigurationFunctionId";
        DROP TABLE bom_configuration_function_term, bom_configuration_predicate, bom_configuration_function;
        """);
}
