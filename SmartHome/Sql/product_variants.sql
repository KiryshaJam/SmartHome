-- Parameter values stay in the existing typed relational catalog.
ALTER TABLE product ADD COLUMN "Kind" integer NOT NULL DEFAULT 0 CHECK ("Kind" BETWEEN 0 AND 2);
ALTER TABLE class_node ADD COLUMN "UsesConfigurator" boolean NOT NULL DEFAULT false;
ALTER TABLE class_parameter ADD COLUMN "IsConfiguration" boolean NOT NULL DEFAULT false;
ALTER TABLE bom_order ADD COLUMN "Customer" varchar(256) NOT NULL DEFAULT '',
 ADD COLUMN "ContactPerson" varchar(256) NOT NULL DEFAULT '', ADD COLUMN "ContactDetails" varchar(256) NOT NULL DEFAULT '',
 ADD COLUMN "DueDate" date, ADD COLUMN "Status" varchar(16) NOT NULL DEFAULT 'Draft' CHECK ("Status" IN ('Draft','Agreed')),
 ADD COLUMN "AgreedAt" timestamptz;
ALTER TABLE bom_order_line ALTER COLUMN "ConfiguredRevisionId" DROP NOT NULL;
ALTER TABLE bom_order_line ADD COLUMN "ProductId" integer, ADD COLUMN "RouteSettingId" integer,
 ADD COLUMN "CostMethod" varchar(16) NOT NULL DEFAULT 'None' CHECK ("CostMethod" IN ('None','Purchase','Route')),
 ADD COLUMN "ProductName" varchar(256) NOT NULL DEFAULT '', ADD COLUMN "ProductShortName" varchar(128) NOT NULL DEFAULT '',
 ADD COLUMN "UnitName" varchar(128) NOT NULL DEFAULT '', ADD COLUMN "MaterialCost" numeric, ADD COLUMN "LaborCost" numeric,
 ADD COLUMN "TotalCost" numeric, ADD COLUMN "Minutes" numeric, ADD COLUMN "UnitPrice" numeric, ADD COLUMN "CalculatedAt" timestamptz;
CREATE TABLE product_variant (
 "ProductId" integer PRIMARY KEY REFERENCES product("Id") ON DELETE RESTRICT,
 "BaseProductId" integer NOT NULL REFERENCES product("Id") ON DELETE RESTRICT,
 "ConfiguredRevisionId" integer UNIQUE REFERENCES bom_revision("Id") ON DELETE RESTRICT,
 "CreatedAt" timestamptz NOT NULL DEFAULT now(), CHECK ("ProductId" <> "BaseProductId")
);
CREATE INDEX "IX_product_variant_BaseProductId" ON product_variant("BaseProductId");
