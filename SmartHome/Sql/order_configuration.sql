CREATE FUNCTION get_config_params(base_product_id int)
RETURNS TABLE("Id" int,"ClassNodeId" int,"ParameterDefinitionId" int,"ParameterGroupId" int,"SortOrder" int,
 "IsRequired" boolean,"IsInherited" boolean,"MinNumberValue" numeric,"MaxNumberValue" numeric,"IsConfiguration" boolean,
 "Name" text,"ValueType" int,"MeasureUnitId" int,"UnitName" text,"EnumClassId" int,"EnumValues" jsonb,
 "IntegerValue" int,"NumberValue" numeric,"StringValue" text,"DateTimeValue" timestamptz,"EnumValueId" int)
LANGUAGE sql STABLE AS $$
 SELECT c."Id",c."ClassNodeId",c."ParameterDefinitionId",c."ParameterGroupId",c."SortOrder",c."IsRequired",c."IsInherited",
 c."MinNumberValue",c."MaxNumberValue",c."IsConfiguration",d."Name"::text,d."ValueType",d."MeasureUnitId",u."ShortName"::text,d."EnumClassId",
 coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e."SortOrder",e."Id") FROM enum_value e WHERE e."EnumClassId"=d."EnumClassId"),'[]'),
 v."IntegerValue",v."NumberValue",v."StringValue"::text,v."DateTimeValue",v."EnumValueId"
 FROM product p JOIN class_parameter c ON c."ClassNodeId"=p."ClassNodeId"
 JOIN parameter_definition d ON d."Id"=c."ParameterDefinitionId" LEFT JOIN measure_unit u ON u."Id"=d."MeasureUnitId"
 LEFT JOIN product_parameter_value v ON v."ProductId"=p."Id" AND v."ClassParameterId"=c."Id"
 WHERE p."Id"=base_product_id AND p."Kind"=1 AND c."IsConfiguration" ORDER BY c."SortOrder",c."Id"
$$;

-- A ready BOM is optional; expression resolution is shared with BomService.
-- JSON is a temporary argument, never a stored column.
CREATE FUNCTION create_variant(base_product_id int, parameter_values jsonb, configured_revision_id int DEFAULT NULL, variant_name text DEFAULT NULL)
RETURNS int LANGUAGE plpgsql AS $$
DECLARE base product; cp record; v jsonb; vals jsonb; new_id int; rid int:=configured_revision_id; title text;
BEGIN
 PERFORM pg_advisory_xact_lock(734021,1);
 SELECT * INTO base FROM product WHERE "Id"=base_product_id AND "Kind"=1;
 IF NOT FOUND THEN RAISE EXCEPTION 'Выберите типовое изделие с конфигуратором.'; END IF;
 IF jsonb_typeof(parameter_values) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Значения параметров должны быть объектом.'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_object_keys(parameter_values) k WHERE NOT EXISTS(SELECT 1 FROM get_config_params(base_product_id) c WHERE k='p'||c."ParameterDefinitionId")) THEN RAISE EXCEPTION 'Неизвестный или неконфигурационный параметр.'; END IF;
 vals:=parameter_values;
 IF rid IS NOT NULL THEN
  IF NOT EXISTS(SELECT 1 FROM bom_revision WHERE "Id"=rid AND "ProductId"=base_product_id AND "IsConfigured" AND "IsFinalized") THEN RAISE EXCEPTION 'Готовый BOM другого изделия.'; END IF;
  IF EXISTS(SELECT 1 FROM get_config_params(base_product_id) c LEFT JOIN bom_parameter b ON b."RevisionId"=rid AND b."DefinitionId"=c."ParameterDefinitionId" LEFT JOIN bom_revision r ON r."Id"=rid LEFT JOIN bom_parameter s ON s."RevisionId"=r."SourceRevisionId" AND s."DefinitionId"=c."ParameterDefinitionId" WHERE b."DefinitionId" IS NULL OR s."Formula" IS NOT NULL) THEN RAISE EXCEPTION 'Параметры конфигурации не согласованы с исходной спецификацией.'; END IF;
  vals:=bom_read_variant(rid)->'values';
  IF EXISTS(SELECT 1 FROM jsonb_each(parameter_values) e
   JOIN class_parameter c ON c."ClassNodeId"=base."ClassNodeId" AND e.key='p'||c."ParameterDefinitionId"
   JOIN parameter_definition d ON d."Id"=c."ParameterDefinitionId"
   WHERE CASE WHEN d."ValueType"=4 THEN (e.value#>>'{}')::timestamptz IS DISTINCT FROM (vals->>e.key)::timestamptz
    ELSE coalesce(e.value,'null'::jsonb) IS DISTINCT FROM coalesce(vals->e.key,'null'::jsonb) END) THEN RAISE EXCEPTION 'Значения конфигурации не соответствуют готовому BOM.'; END IF;
 END IF;
 title:=coalesce(nullif(btrim(variant_name),''),base."Name"||' — исполнение');
 IF length(title)>256 THEN RAISE EXCEPTION 'Название исполнения: не более 256 символов.'; END IF;
 new_id:=nextval(pg_get_serial_sequence('product','Id'));
 INSERT INTO product("Id","Name","ShortName","ClassNodeId","Kind","PurchasePrice")
 VALUES(new_id,left(title,256-length(new_id::text)-2)||' #'||new_id, 'variant-'||new_id,base."ClassNodeId",2,NULL);
 FOR cp IN SELECT c.*,d."ValueType" FROM class_parameter c JOIN parameter_definition d ON d."Id"=c."ParameterDefinitionId" WHERE c."ClassNodeId"=base."ClassNodeId" LOOP
  IF cp."IsConfiguration" OR rid IS NOT NULL AND vals ? ('p'||cp."ParameterDefinitionId") THEN
   v:=vals->('p'||cp."ParameterDefinitionId");
  ELSE
   SELECT coalesce(to_jsonb(p."IntegerValue"),to_jsonb(p."NumberValue"),to_jsonb(p."StringValue"),to_jsonb(p."DateTimeValue"),to_jsonb(p."EnumValueId")) INTO v FROM product_parameter_value p WHERE p."ProductId"=base_product_id AND p."ClassParameterId"=cp."Id";
  END IF;
  IF v IS NULL OR v='null' THEN
   IF cp."IsRequired" THEN RAISE EXCEPTION 'Заполните обязательный параметр p%.',cp."ParameterDefinitionId"; END IF;
   CONTINUE;
  END IF;
  IF (cp."ValueType" IN (1,2,5) AND jsonb_typeof(v)<>'number') OR (cp."ValueType" IN (3,4) AND jsonb_typeof(v)<>'string') OR (cp."ValueType" IN (1,5) AND (v#>>'{}')::numeric<>trunc((v#>>'{}')::numeric)) THEN RAISE EXCEPTION 'Неверный тип параметра p%.',cp."ParameterDefinitionId"; END IF;
  IF cp."ValueType"=2 AND (v#>>'{}')::numeric<>round((v#>>'{}')::numeric,4) THEN RAISE EXCEPTION 'Число поддерживает не более четырёх знаков после запятой.'; END IF;
  IF cp."ValueType"=4 AND (v#>>'{}') !~ '(Z|[+-][0-9]{2}:[0-9]{2})$' THEN RAISE EXCEPTION 'Дата параметра должна содержать часовой пояс.'; END IF;
  INSERT INTO product_parameter_value("ProductId","ClassParameterId","IntegerValue","NumberValue","StringValue","DateTimeValue","EnumValueId")
  VALUES(new_id,cp."Id",CASE WHEN cp."ValueType"=1 THEN (v#>>'{}')::numeric::int END,CASE WHEN cp."ValueType"=2 THEN (v#>>'{}')::numeric END,
   CASE WHEN cp."ValueType"=3 THEN v#>>'{}' END,CASE WHEN cp."ValueType"=4 THEN (v#>>'{}')::timestamptz END,CASE WHEN cp."ValueType"=5 THEN (v#>>'{}')::numeric::int END);
 END LOOP;
 INSERT INTO product_variant("ProductId","BaseProductId","ConfiguredRevisionId") VALUES(new_id,base_product_id,rid);
 RETURN new_id;
EXCEPTION WHEN invalid_text_representation OR invalid_datetime_format OR datetime_field_overflow THEN
 RAISE EXCEPTION 'Неверный формат значения параметра.';
END $$;

CREATE FUNCTION task7_catalog_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_TABLE_NAME='product_variant' THEN
  IF TG_OP<>'INSERT' THEN RAISE EXCEPTION 'Исполнение неизменяемо; создайте другое исполнение.'; END IF;
  IF NOT EXISTS(SELECT 1 FROM product p JOIN product b ON b."Id"=NEW."BaseProductId" WHERE p."Id"=NEW."ProductId" AND p."Kind"=2 AND b."Kind"=1 AND p."ClassNodeId"=b."ClassNodeId") OR
   (NEW."ConfiguredRevisionId" IS NOT NULL AND NOT EXISTS(SELECT 1 FROM bom_revision r WHERE r."Id"=NEW."ConfiguredRevisionId" AND r."ProductId"=NEW."BaseProductId" AND r."IsConfigured" AND r."IsFinalized")) THEN RAISE EXCEPTION 'Неверная база, класс или BOM исполнения.'; END IF;
 ELSIF TG_TABLE_NAME='product_parameter_value' THEN
  IF EXISTS(SELECT 1 FROM product_variant WHERE "ProductId"=CASE WHEN TG_OP='DELETE' THEN OLD."ProductId" ELSE NEW."ProductId" END OR TG_OP='UPDATE' AND "ProductId"=OLD."ProductId") THEN RAISE EXCEPTION 'Значения исполнения неизменяемы.'; END IF;
 ELSIF TG_TABLE_NAME='product' THEN
  IF TG_OP<>'INSERT' AND OLD."Kind"=2 THEN RAISE EXCEPTION 'Исполнение неизменяемо; создайте другое исполнение.'; END IF;
  IF TG_OP='UPDATE' AND NEW."Kind"<>OLD."Kind" AND EXISTS(SELECT 1 FROM bom_order_line WHERE "ProductId"=OLD."Id") THEN RAISE EXCEPTION 'Вид заказанного изделия зафиксирован.'; END IF;
  IF TG_OP='UPDATE' AND (NEW."ClassNodeId",NEW."Kind") IS DISTINCT FROM (OLD."ClassNodeId",OLD."Kind") AND EXISTS(SELECT 1 FROM product_variant WHERE "BaseProductId"=OLD."Id") THEN RAISE EXCEPTION 'База используется исполнениями: класс и вид зафиксированы.'; END IF;
  IF TG_OP<>'DELETE' AND NOT EXISTS(SELECT 1 FROM class_node WHERE "Id"=NEW."ClassNodeId" AND "UsesConfigurator"=(NEW."Kind" IN (1,2))) THEN RAISE EXCEPTION 'Вид изделия не соответствует признаку конфигуратора класса.'; END IF;
 ELSIF TG_TABLE_NAME='class_node' THEN
  IF NEW."MeasureUnitId" IS DISTINCT FROM OLD."MeasureUnitId" AND EXISTS(SELECT 1 FROM product p JOIN product_variant v ON v."ProductId"=p."Id" WHERE p."ClassNodeId"=OLD."Id") THEN RAISE EXCEPTION 'Единица созданных исполнений зафиксирована.'; END IF;
  IF TG_OP='UPDATE' AND NEW."UsesConfigurator"<>OLD."UsesConfigurator" THEN
   IF EXISTS(SELECT 1 FROM product_variant v JOIN product p ON p."Id"=v."BaseProductId" WHERE p."ClassNodeId"=OLD."Id") THEN RAISE EXCEPTION 'Класс используется исполнениями.'; END IF;
   UPDATE product SET "Kind"=CASE WHEN NEW."UsesConfigurator" THEN 1 ELSE 0 END WHERE "ClassNodeId"=OLD."Id";
  END IF;
 ELSIF TG_TABLE_NAME='class_parameter' THEN
  IF TG_OP<>'INSERT' AND (TG_OP='DELETE' OR (NEW."IsConfiguration",NEW."IsRequired",NEW."MinNumberValue",NEW."MaxNumberValue") IS DISTINCT FROM (OLD."IsConfiguration",OLD."IsRequired",OLD."MinNumberValue",OLD."MaxNumberValue")) AND EXISTS(SELECT 1 FROM product p JOIN product_variant v ON v."ProductId"=p."Id" WHERE p."ClassNodeId"=OLD."ClassNodeId") THEN RAISE EXCEPTION 'Настройки параметров созданных исполнений зафиксированы.'; END IF;
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $$;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['product','product_variant','product_parameter_value','class_parameter'] LOOP
  EXECUTE format('CREATE TRIGGER task7_catalog_guard BEFORE INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION task7_catalog_guard()',t);
 END LOOP;
END $$;
-- Run class-kind synchronization after the class flag is visible to product guards.
CREATE TRIGGER task7_catalog_guard AFTER UPDATE ON class_node FOR EACH ROW EXECUTE FUNCTION task7_catalog_guard();

CREATE FUNCTION task7_variant_complete() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF EXISTS(SELECT 1 FROM product p WHERE p."Id"=NEW."Id" AND p."Kind"=2 AND NOT EXISTS(SELECT 1 FROM product_variant v WHERE v."ProductId"=p."Id")) THEN RAISE EXCEPTION 'Исполнение должно иметь связь с базой.'; END IF;
 RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER task7_variant_complete AFTER INSERT OR UPDATE ON product DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION task7_variant_complete();

CREATE OR REPLACE FUNCTION bom_order_line_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE p product; v product_variant; owner bom_order; technology_product int;
BEGIN
 SELECT * INTO owner FROM bom_order WHERE "Id"=CASE WHEN TG_OP='DELETE' THEN OLD."OrderId" ELSE NEW."OrderId" END FOR UPDATE;
 IF owner."Status"='Agreed' THEN RAISE EXCEPTION 'Согласованный заказ защищён. Верните его в черновик.'; END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 SELECT * INTO p FROM product WHERE "Id"=NEW."ProductId";
 IF NOT FOUND OR p."Kind"=1 THEN RAISE EXCEPTION 'В заказ добавляют обычное изделие или конкретное исполнение.'; END IF;
 technology_product:=p."Id";
 IF p."Kind"=2 THEN
  SELECT * INTO STRICT v FROM product_variant WHERE "ProductId"=p."Id";
  IF NEW."ConfiguredRevisionId" IS DISTINCT FROM v."ConfiguredRevisionId" THEN RAISE EXCEPTION 'BOM строки не соответствует исполнению.'; END IF;
  technology_product:=v."BaseProductId";
 END IF;
 IF NEW."ConfiguredRevisionId" IS NOT NULL AND NOT EXISTS(SELECT 1 FROM bom_revision WHERE "Id"=NEW."ConfiguredRevisionId" AND "ProductId"=technology_product AND "IsConfigured" AND "IsFinalized") THEN RAISE EXCEPTION 'Выберите готовый BOM этого изделия.'; END IF;
 IF NEW."RouteSettingId" IS NOT NULL AND NOT EXISTS(SELECT 1 FROM tech_route_setting WHERE "Id"=NEW."RouteSettingId" AND "ProductId"=technology_product AND "RevisionId" IS NOT DISTINCT FROM NEW."ConfiguredRevisionId" AND "Kind"<>'template') THEN RAISE EXCEPTION 'Маршрут не соответствует изделию и готовому BOM.'; END IF;
 IF NEW."CostMethod"='Route' AND NEW."RouteSettingId" IS NULL OR NEW."CostMethod"<>'Route' AND NEW."RouteSettingId" IS NOT NULL THEN RAISE EXCEPTION 'Выберите явный способ калькуляции и соответствующий маршрут.'; END IF;
 IF TG_OP='UPDATE' AND (NEW."ProductId",NEW."ConfiguredRevisionId",NEW."RouteSettingId",NEW."CostMethod",NEW."Quantity") IS DISTINCT FROM (OLD."ProductId",OLD."ConfiguredRevisionId",OLD."RouteSettingId",OLD."CostMethod",OLD."Quantity") THEN
  NEW."MaterialCost":=NULL; NEW."LaborCost":=NULL; NEW."TotalCost":=NULL; NEW."Minutes":=NULL; NEW."UnitPrice":=NULL; NEW."CalculatedAt":=NULL;
 END IF;
 RETURN NEW;
END $$;
DROP TRIGGER bom_order_line_guard ON bom_order_line;
CREATE TRIGGER bom_order_line_guard BEFORE INSERT OR UPDATE OR DELETE ON bom_order_line FOR EACH ROW EXECUTE FUNCTION bom_order_line_guard();

CREATE FUNCTION task7_order_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='DELETE' THEN
  IF OLD."Status"='Agreed' THEN RAISE EXCEPTION 'Согласованный заказ защищён.'; END IF;
  RETURN OLD;
 END IF;
 IF TG_OP='INSERT' AND NEW."Status"<>'Draft' THEN RAISE EXCEPTION 'Новый заказ должен быть черновиком.'; END IF;
 IF TG_OP='UPDATE' THEN
  IF (NEW."Number",NEW."Date") IS DISTINCT FROM (OLD."Number",OLD."Date") THEN RAISE EXCEPTION 'Номер и дата заказа зафиксированы.'; END IF;
  IF OLD."Status"='Agreed' AND (NEW."Status"<>'Draft' OR (NEW."Customer",NEW."ContactPerson",NEW."ContactDetails",NEW."DueDate") IS DISTINCT FROM (OLD."Customer",OLD."ContactPerson",OLD."ContactDetails",OLD."DueDate")) THEN RAISE EXCEPTION 'Сначала явно верните заказ в черновик.'; END IF;
  IF NEW."UpdateToken"<>OLD."UpdateToken"+1 THEN RAISE EXCEPTION 'Требуется следующая версия заказа.'; END IF;
 END IF;
 IF NEW."Status"='Agreed' THEN
  IF btrim(NEW."Customer")='' OR btrim(NEW."ContactPerson")='' OR btrim(NEW."ContactDetails")='' OR NEW."DueDate" IS NULL OR NEW."DueDate"<NEW."Date" OR NOT EXISTS(SELECT 1 FROM bom_order_line WHERE "OrderId"=NEW."Id") OR EXISTS(SELECT 1 FROM bom_order_line WHERE "OrderId"=NEW."Id" AND ("TotalCost" IS NULL OR "CalculatedAt" IS NULL)) THEN RAISE EXCEPTION 'Для согласования заполните заказчика, контакты, срок и рассчитайте все позиции.'; END IF;
  NEW."AgreedAt":=now();
 ELSE NEW."AgreedAt":=NULL;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER task7_order_guard BEFORE INSERT OR UPDATE OR DELETE ON bom_order FOR EACH ROW EXECUTE FUNCTION task7_order_guard();
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['product_variant','bom_order','bom_order_line'] LOOP
  EXECUTE format('CREATE TRIGGER task7_write_lock BEFORE INSERT OR UPDATE OR DELETE ON %I FOR EACH STATEMENT EXECUTE FUNCTION lock_catalog_write()',t);
 END LOOP;
END $$;

CREATE FUNCTION add_to_order(order_id int, product_id int, quantity numeric, expected_update_token int DEFAULT NULL)
RETURNS int LANGUAGE plpgsql AS $$
DECLARE o bom_order; pos int; p product; rid int;
BEGIN
 PERFORM pg_advisory_xact_lock(734021,1);
 SELECT * INTO o FROM bom_order WHERE "Id"=order_id FOR UPDATE;
 IF NOT FOUND OR o."Status"<>'Draft' THEN RAISE EXCEPTION 'Заказ не найден или согласован.'; END IF;
 IF expected_update_token IS NOT NULL AND o."UpdateToken"<>expected_update_token THEN RAISE EXCEPTION 'Заказ уже изменён. Обновите страницу.'; END IF;
 SELECT * INTO p FROM product WHERE "Id"=product_id;
 IF NOT FOUND OR p."Kind"=1 THEN RAISE EXCEPTION 'Типовое изделие нельзя добавить напрямую.'; END IF;
 SELECT "ConfiguredRevisionId" INTO rid FROM product_variant WHERE "ProductId"=product_id;
 SELECT coalesce(max("SortOrder"),-1)+1 INTO pos FROM bom_order_line WHERE "OrderId"=order_id;
 INSERT INTO bom_order_line("OrderId","SortOrder","ProductId","ConfiguredRevisionId","Quantity","ProductName","ProductShortName","UnitName")
 SELECT order_id,pos,p."Id",rid,quantity,p."Name",p."ShortName",coalesce(u."ShortName",'') FROM class_node c LEFT JOIN measure_unit u ON u."Id"=c."MeasureUnitId" WHERE c."Id"=p."ClassNodeId";
 UPDATE bom_order SET "UpdateToken"="UpdateToken"+1 WHERE "Id"=order_id;
 RETURN pos;
END $$;

-- A route referenced by an order may change its norms, but not its target.
CREATE FUNCTION task7_route_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF (NEW."ProductId",NEW."RevisionId",NEW."Kind") IS DISTINCT FROM (OLD."ProductId",OLD."RevisionId",OLD."Kind") AND EXISTS(SELECT 1 FROM bom_order_line WHERE "RouteSettingId"=OLD."Id") THEN RAISE EXCEPTION 'Назначение используемого маршрута зафиксировано.'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER task7_route_guard BEFORE UPDATE ON tech_route_setting FOR EACH ROW EXECUTE FUNCTION task7_route_guard();

CREATE OR REPLACE FUNCTION inherit_class_parameters(p_class_id integer) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE affected integer;
BEGIN
    INSERT INTO class_parameter ("ClassNodeId", "ParameterDefinitionId", "ParameterGroupId", "SortOrder", "IsRequired", "IsConfiguration", "IsInherited", "MinNumberValue", "MaxNumberValue")
    SELECT c."Id", p."ParameterDefinitionId", p."ParameterGroupId", p."SortOrder", p."IsRequired", p."IsConfiguration", true, p."MinNumberValue", p."MaxNumberValue"
    FROM class_node c JOIN class_parameter p ON p."ClassNodeId" = c."ParentId"
    WHERE c."Id" = p_class_id
    ON CONFLICT ("ClassNodeId", "ParameterDefinitionId") DO NOTHING;
    GET DIAGNOSTICS affected = ROW_COUNT;
    RETURN affected;
END $$;

CREATE OR REPLACE FUNCTION spread_new_parameter() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO class_parameter ("ClassNodeId", "ParameterDefinitionId", "ParameterGroupId", "SortOrder", "IsRequired", "IsConfiguration", "IsInherited", "MinNumberValue", "MaxNumberValue")
    SELECT c."Id", NEW."ParameterDefinitionId", NEW."ParameterGroupId", NEW."SortOrder", NEW."IsRequired", NEW."IsConfiguration", true, NEW."MinNumberValue", NEW."MaxNumberValue"
    FROM class_node c WHERE c."ParentId" = NEW."ClassNodeId"
    ON CONFLICT ("ClassNodeId", "ParameterDefinitionId") DO NOTHING;
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION copy_parameter_to_descendants(p_class integer,p_parameter integer) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE affected integer;
BEGIN
 INSERT INTO class_parameter("ClassNodeId","ParameterDefinitionId","ParameterGroupId","SortOrder","IsRequired","IsConfiguration","IsInherited","MinNumberValue","MaxNumberValue")
 SELECT c."Id",p."ParameterDefinitionId",p."ParameterGroupId",p."SortOrder",p."IsRequired",p."IsConfiguration",true,p."MinNumberValue",p."MaxNumberValue"
 FROM find_children(p_class) c CROSS JOIN class_parameter p
 WHERE c."Id"<>p_class AND p."Id"=p_parameter AND p."ClassNodeId"=p_class
 ON CONFLICT("ClassNodeId","ParameterDefinitionId") DO NOTHING;
 GET DIAGNOSTICS affected=ROW_COUNT;
 RETURN affected;
END $$;

CREATE OR REPLACE FUNCTION add_product(p_name text,p_short text,p_class integer) RETURNS integer LANGUAGE sql AS $$
 INSERT INTO product("Name","ShortName","ClassNodeId","Kind") SELECT p_name,p_short,p_class,CASE WHEN "UsesConfigurator" THEN 1 ELSE 0 END FROM class_node WHERE "Id"=p_class RETURNING "Id"
$$;
CREATE OR REPLACE FUNCTION add_product(p_name text,p_short text,p_class integer,p_price numeric) RETURNS integer LANGUAGE sql AS $$
 INSERT INTO product("Name","ShortName","ClassNodeId","PurchasePrice","Kind") SELECT p_name,p_short,p_class,p_price,CASE WHEN "UsesConfigurator" THEN 1 ELSE 0 END FROM class_node WHERE "Id"=p_class RETURNING "Id"
$$;
CREATE OR REPLACE FUNCTION calc_order_bom(order_id int, class_id int DEFAULT NULL)
RETURNS TABLE(product_id int,name text,unit_id int,unit text,required_quantity numeric) LANGUAGE sql STABLE AS $$
 WITH lines AS MATERIALIZED (SELECT * FROM bom_order_line WHERE "OrderId"=order_id AND "ConfiguredRevisionId" IS NOT NULL)
 SELECT f.product_id,f.name,f.unit_id,f.unit,sum(f.required_quantity) FROM lines l
 CROSS JOIN LATERAL calc_bom(l."ConfiguredRevisionId",l."Quantity",class_id) f
 GROUP BY f.product_id,f.name,f.unit_id,f.unit ORDER BY f.name,f.unit_id
$$;

CREATE OR REPLACE FUNCTION create_modification(base_revision_id int, name text, short_name text, reason text) RETURNS int LANGUAGE plpgsql AS $$
DECLARE pid int; b bom_revision; document jsonb;
BEGIN
 SELECT * INTO STRICT b FROM bom_revision WHERE "Id"=base_revision_id AND NOT "IsConfigured";
 INSERT INTO product("Name","ShortName","ClassNodeId","Kind") SELECT name,short_name,"ClassNodeId","Kind" FROM product WHERE "Id"=b."ProductId" RETURNING "Id" INTO pid;
 document:=bom_read_document(b."Id") || '{"positions":[]}'::jsonb;
 PERFORM register_change(pid,b."UnitId",NULL,b."Id",document,reason);
 RETURN pid;
END $$;

CREATE OR REPLACE FUNCTION task7_variant_complete() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE p product; v product_variant;
BEGIN
 SELECT * INTO p FROM product WHERE "Id"=NEW."Id";
 IF p."Kind"<>2 OR p."Id" IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO v FROM product_variant WHERE "ProductId"=p."Id";
 IF NOT FOUND THEN RAISE EXCEPTION 'Исполнение должно иметь связь с базой.'; END IF;
 IF EXISTS(SELECT 1 FROM class_parameter c WHERE c."ClassNodeId"=p."ClassNodeId" AND c."IsRequired" AND NOT EXISTS(SELECT 1 FROM product_parameter_value x WHERE x."ProductId"=p."Id" AND x."ClassParameterId"=c."Id")) THEN RAISE EXCEPTION 'Не заполнены обязательные характеристики исполнения.'; END IF;
 IF v."ConfiguredRevisionId" IS NOT NULL AND EXISTS(
  SELECT 1 FROM bom_parameter b
  LEFT JOIN class_parameter c ON c."ClassNodeId"=p."ClassNodeId" AND c."ParameterDefinitionId"=b."DefinitionId"
  LEFT JOIN product_parameter_value x ON x."ProductId"=p."Id" AND x."ClassParameterId"=c."Id"
  WHERE b."RevisionId"=v."ConfiguredRevisionId" AND
   (c."Id" IS NULL OR (x."IntegerValue",x."NumberValue",x."StringValue",x."EnumValueId",x."DateTimeValue") IS DISTINCT FROM
    (b."IntegerValue",b."NumberValue",b."StringValue",b."EnumValueId",CASE WHEN b."DateTimeTicks" IS NOT NULL THEN (bom_date_json(b."DateTimeTicks")#>>'{}')::timestamptz END))) THEN RAISE EXCEPTION 'Характеристики исполнения не соответствуют фиксированному BOM.'; END IF;
 RETURN NULL;
END $$;
ALTER TABLE bom_order_line ADD CONSTRAINT task7_cost_values CHECK (
 ("MaterialCost" IS NULL OR "MaterialCost">=0 AND "MaterialCost"::text NOT IN ('NaN','Infinity','-Infinity')) AND
 ("LaborCost" IS NULL OR "LaborCost">=0 AND "LaborCost"::text NOT IN ('NaN','Infinity','-Infinity')) AND
 ("TotalCost" IS NULL OR "TotalCost">=0 AND "TotalCost"::text NOT IN ('NaN','Infinity','-Infinity')) AND
 ("Minutes" IS NULL OR "Minutes">=0 AND "Minutes"::text NOT IN ('NaN','Infinity','-Infinity')) AND
 ("TotalCost" IS NULL OR "CalculatedAt" IS NOT NULL AND "MaterialCost" IS NOT NULL AND "LaborCost" IS NOT NULL AND "TotalCost"="MaterialCost"+"LaborCost"));

CREATE FUNCTION task7_technology_base_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF EXISTS(SELECT 1 FROM product WHERE "Id"=NEW."ProductId" AND "Kind"=2) THEN
  RAISE EXCEPTION 'Технология и спецификация относятся к базовому изделию, а не каталоговому исполнению.';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER task7_technology_base_guard BEFORE INSERT OR UPDATE ON bom_revision FOR EACH ROW EXECUTE FUNCTION task7_technology_base_guard();
CREATE TRIGGER task7_technology_base_guard BEFORE INSERT OR UPDATE ON tech_route_setting FOR EACH ROW EXECUTE FUNCTION task7_technology_base_guard();
