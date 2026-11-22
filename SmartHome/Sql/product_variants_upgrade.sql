-- Public CreateVariant required a name; nested imports used NULL. Ordered roots
-- are included independently of their name. Do not promote technical snapshots.
CREATE TEMP TABLE task7_roots ON COMMIT DROP AS
 SELECT r.* FROM bom_revision r WHERE r."IsConfigured" AND r."IsFinalized"
 AND (r."Name" IS NOT NULL OR EXISTS(SELECT 1 FROM bom_order_line l WHERE l."ConfiguredRevisionId"=r."Id"));
DO $$ DECLARE c class_node; new_class int; BEGIN
 FOR c IN SELECT DISTINCT n.* FROM class_node n JOIN product p ON p."ClassNodeId"=n."Id" JOIN task7_roots r ON r."ProductId"=p."Id" LOOP
  IF EXISTS(SELECT 1 FROM product p WHERE p."ClassNodeId"=c."Id" AND NOT EXISTS(SELECT 1 FROM task7_roots r WHERE r."ProductId"=p."Id")) THEN
   -- The user explicitly approved this split of the historical educational catalog.
   IF c."ShortName"<>'home-assemblies' OR EXISTS(SELECT 1 FROM product p WHERE p."ClassNodeId"=c."Id" AND p."ShortName" NOT IN ('smart-home-kit','smart-home-kit-plus','control-unit')) THEN
    RAISE EXCEPTION 'Смешанные роли изделий класса % (%). Требуется явное решение о разделении класса.',c."Id",c."Name";
   END IF;
   INSERT INTO class_node("Name","ShortName","ParentId","IsTerminal","SortOrder","MeasureUnitId","UsesConfigurator")
   VALUES('Комплекты с конфигуратором','configurable-home-kits',c."ParentId",true,c."SortOrder",c."MeasureUnitId",true) RETURNING "Id" INTO new_class;
   INSERT INTO class_parameter("ClassNodeId","ParameterDefinitionId","ParameterGroupId","SortOrder","IsRequired","IsInherited","MinNumberValue","MaxNumberValue","IsConfiguration")
   SELECT new_class,"ParameterDefinitionId","ParameterGroupId","SortOrder","IsRequired",false,"MinNumberValue","MaxNumberValue",false FROM class_parameter WHERE "ClassNodeId"=c."Id"
   ON CONFLICT ("ClassNodeId","ParameterDefinitionId") DO NOTHING;
   UPDATE product SET "ClassNodeId"=new_class WHERE "ClassNodeId"=c."Id" AND "Id" IN (SELECT "ProductId" FROM task7_roots);
  ELSE
   UPDATE class_node SET "UsesConfigurator"=true WHERE "Id"=c."Id";
  END IF;
 END LOOP;
END $$;
UPDATE product p SET "Kind"=1 FROM class_node c WHERE c."Id"=p."ClassNodeId" AND c."UsesConfigurator";
UPDATE class_parameter c SET "IsConfiguration"=true WHERE EXISTS(
 SELECT 1 FROM product p JOIN task7_roots r ON r."ProductId"=p."Id"
 JOIN bom_parameter s ON s."RevisionId"=r."SourceRevisionId" AND s."DefinitionId"=c."ParameterDefinitionId"
 WHERE p."ClassNodeId"=c."ClassNodeId" AND s."Formula" IS NULL);
DO $$ DECLARE r record; pid int; BEGIN
 FOR r IN SELECT * FROM task7_roots ORDER BY "Id" LOOP
  IF EXISTS(SELECT 1 FROM bom_parameter b JOIN product p ON p."Id"=r."ProductId"
   LEFT JOIN class_parameter c ON c."ClassNodeId"=p."ClassNodeId" AND c."ParameterDefinitionId"=b."DefinitionId"
   LEFT JOIN parameter_definition d ON d."Id"=c."ParameterDefinitionId"
   WHERE b."RevisionId"=r."Id" AND (c."Id" IS NULL OR d."ValueType"<>b."Type")) THEN
   RAISE EXCEPTION 'Исторические параметры BOM % не совместимы с назначениями класса. Требуется явное сопоставление.',r."Id";
  END IF;
  IF EXISTS(SELECT 1 FROM bom_parameter b WHERE b."RevisionId"=r."Id" AND b."NumberValue"<>round(b."NumberValue",4)) THEN
   RAISE EXCEPTION 'BOM % содержит число точнее каталожных numeric(18,4). Требуется явное решение без округления.',r."Id";
  END IF;
  IF EXISTS(SELECT 1 FROM product p JOIN class_parameter c ON c."ClassNodeId"=p."ClassNodeId" WHERE p."Id"=r."ProductId" AND c."IsRequired" AND NOT EXISTS(
   SELECT 1 FROM bom_parameter b WHERE b."RevisionId"=r."Id" AND b."DefinitionId"=c."ParameterDefinitionId" AND num_nonnulls(b."IntegerValue",b."NumberValue",b."StringValue",b."DateTimeTicks",b."EnumValueId")=1)) THEN
   RAISE EXCEPTION 'Исторический BOM % не содержит обязательную характеристику текущего класса. Нельзя брать значение из текущей базы.',r."Id";
  END IF;
  pid:=nextval(pg_get_serial_sequence('product','Id'));
  INSERT INTO product("Id","Name","ShortName","ClassNodeId","Kind","PurchasePrice")
  SELECT pid,left(coalesce(r."Name",p."Name"||' — исполнение'),240)||' #'||pid,'variant-'||pid,p."ClassNodeId",2,NULL FROM product p WHERE p."Id"=r."ProductId";
  INSERT INTO product_parameter_value("ProductId","ClassParameterId","IntegerValue","NumberValue","StringValue","DateTimeValue","EnumValueId")
  SELECT pid,c."Id",b."IntegerValue",b."NumberValue",b."StringValue",CASE WHEN b."DateTimeTicks" IS NOT NULL THEN (bom_date_json(b."DateTimeTicks")#>>'{}')::timestamptz END,b."EnumValueId"
  FROM bom_parameter b JOIN product p ON p."Id"=r."ProductId" JOIN class_parameter c ON c."ClassNodeId"=p."ClassNodeId" AND c."ParameterDefinitionId"=b."DefinitionId"
  WHERE b."RevisionId"=r."Id" AND num_nonnulls(b."IntegerValue",b."NumberValue",b."StringValue",b."DateTimeTicks",b."EnumValueId")=1;
  INSERT INTO product_variant("ProductId","BaseProductId","ConfiguredRevisionId","CreatedAt") VALUES(pid,r."ProductId",r."Id",r."CreatedAt");
 END LOOP;
END $$;
UPDATE bom_order_line l SET "ProductId"=v."ProductId", "ProductName"=p."Name", "ProductShortName"=p."ShortName", "UnitName"=u."ShortName"
FROM product_variant v JOIN product p ON p."Id"=v."ProductId" JOIN bom_revision r ON r."Id"=v."ConfiguredRevisionId" JOIN measure_unit u ON u."Id"=r."UnitId"
WHERE l."ConfiguredRevisionId"=v."ConfiguredRevisionId";
ALTER TABLE bom_order_line ALTER COLUMN "ProductId" SET NOT NULL;
ALTER TABLE bom_order_line ADD CONSTRAINT "FK_bom_order_line_product_ProductId" FOREIGN KEY ("ProductId") REFERENCES product("Id") ON DELETE RESTRICT,
 ADD CONSTRAINT "FK_bom_order_line_tech_route_setting_RouteSettingId" FOREIGN KEY ("RouteSettingId") REFERENCES tech_route_setting("Id") ON DELETE RESTRICT;
CREATE INDEX "IX_bom_order_line_ProductId" ON bom_order_line("ProductId");
CREATE INDEX "IX_bom_order_line_RouteSettingId" ON bom_order_line("RouteSettingId");
