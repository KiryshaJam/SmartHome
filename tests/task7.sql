-- Run only on a migrated disposable copy. No fixture changes survive.
\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE cls int; base int; definition int; binding int; variant int; oid int; before_count int; child int; inherited int; r int;
BEGIN
 IF EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND data_type IN ('json','jsonb')) THEN RAISE EXCEPTION 'Serialized columns exist'; END IF;
 IF (SELECT count(*) FROM pg_constraint WHERE conrelid='product_variant'::regclass AND contype='f')<>3 THEN RAISE EXCEPTION 'Variant foreign keys missing'; END IF;
 IF (SELECT count(*) FROM pg_constraint WHERE conrelid='bom_order_line'::regclass AND contype='f')<>4 THEN RAISE EXCEPTION 'Line foreign keys missing'; END IF;
 INSERT INTO class_node("Name","ShortName","IsTerminal","SortOrder","MeasureUnitId","UsesConfigurator") VALUES('SQL config test','sql_t7_config',true,0,1,true) RETURNING "Id" INTO cls;
 definition:=describe_parameter('SQL config count','sql_t7_count',1);
 INSERT INTO class_parameter("ClassNodeId","ParameterDefinitionId","SortOrder","IsRequired","IsInherited","IsConfiguration","MinNumberValue","MaxNumberValue") VALUES(cls,definition,0,true,false,true,1,10) RETURNING "Id" INTO binding;
 base:=add_product('SQL configurable base','sql_t7_base',cls);
 IF (SELECT "Kind" FROM product WHERE "Id"=base)<>1 OR (SELECT count(*) FROM get_config_params(base))<>1 THEN RAISE EXCEPTION 'Class/config parameter mismatch'; END IF;
 SELECT count(*) INTO before_count FROM product;
 BEGIN
  PERFORM create_variant(base,jsonb_build_object('p'||definition,2.5));
  RAISE EXCEPTION 'Fractional integer accepted' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 BEGIN
  PERFORM create_variant(base,jsonb_build_object('p'||definition,11));
  RAISE EXCEPTION 'Range accepted' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 BEGIN
  PERFORM create_variant(base,'{}');
  RAISE EXCEPTION 'Missing required value accepted' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 BEGIN
  PERFORM create_variant(base,jsonb_build_object('p'||definition,2,'alien',1));
  RAISE EXCEPTION 'Unknown key accepted' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 IF (SELECT count(*) FROM product)<>before_count THEN RAISE EXCEPTION 'Partial variant leaked'; END IF;
 variant:=create_variant(base,jsonb_build_object('p'||definition,2));
 IF (SELECT "IntegerValue" FROM product_parameter_value WHERE "ProductId"=variant)<>2 THEN RAISE EXCEPTION 'Selected value lost'; END IF;
 BEGIN
  PERFORM register_change(variant,1,NULL,NULL,'{}','not a base');
  RAISE EXCEPTION 'A new BOM was assigned to a catalog variant' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM<>'Технология и спецификация относятся к базовому изделию, а не каталоговому исполнению.' THEN RAISE; END IF;
 END;
 BEGIN
  UPDATE product_parameter_value SET "IntegerValue"=3 WHERE "ProductId"=variant;
  RAISE EXCEPTION 'Immutable value changed' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 BEGIN
  DELETE FROM product_variant WHERE "ProductId"=variant;
  RAISE EXCEPTION 'Variant link deleted' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 BEGIN
  UPDATE class_node SET "UsesConfigurator"=false WHERE "Id"=cls;
  RAISE EXCEPTION 'Class flag bypassed variant protection' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 BEGIN
  UPDATE class_parameter SET "IsConfiguration"=false WHERE "Id"=binding;
  RAISE EXCEPTION 'Config flag changed on immutable variant' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 BEGIN
  UPDATE parameter_definition SET "ValueType"=3 WHERE "Id"=definition;
  RAISE EXCEPTION 'Definition type changed' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 INSERT INTO bom_order("Number","Date","UpdateToken") VALUES('sql-t7-order',current_date,1) RETURNING "Id" INTO oid;
 BEGIN
  PERFORM add_to_order(oid,base,1);
  RAISE EXCEPTION 'Base added directly' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 PERFORM add_to_order(oid,variant,2,1);
 IF (SELECT "UpdateToken" FROM bom_order WHERE "Id"=oid)<>2 THEN RAISE EXCEPTION 'ADD_TO_ORDER token not advanced'; END IF;
 BEGIN
  PERFORM add_to_order(oid,variant,1,1);
  RAISE EXCEPTION 'Stale SQL token accepted' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 IF (SELECT count(*) FROM bom_order_line WHERE "OrderId"=oid)<>1 THEN RAISE EXCEPTION 'Atomic SQL add failed'; END IF;
 BEGIN
  UPDATE bom_order SET "Status"='Agreed',"UpdateToken"="UpdateToken"+1 WHERE "Id"=oid;
  RAISE EXCEPTION 'Incomplete order agreed' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 UPDATE bom_order_line SET "CostMethod"='Purchase' WHERE "OrderId"=oid;
 UPDATE bom_order_line SET "MaterialCost"=4,"LaborCost"=0,"TotalCost"=4,"CalculatedAt"=now() WHERE "OrderId"=oid;
 UPDATE bom_order SET "Customer"='SQL customer',"ContactPerson"='SQL contact',"ContactDetails"='sql@example.test',"DueDate"=current_date,"Status"='Agreed',"UpdateToken"="UpdateToken"+1 WHERE "Id"=oid;
 BEGIN
  UPDATE bom_order_line SET "Quantity"=3 WHERE "OrderId"=oid;
  RAISE EXCEPTION 'Agreed line changed' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 BEGIN
  DELETE FROM bom_order_line WHERE "OrderId"=oid;
  RAISE EXCEPTION 'Agreed line deleted' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 BEGIN
  UPDATE bom_order SET "Customer"='Changed',"UpdateToken"="UpdateToken"+1 WHERE "Id"=oid;
  RAISE EXCEPTION 'Agreed header changed' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN NULL; END;
 UPDATE bom_order SET "Status"='Draft',"UpdateToken"="UpdateToken"+1 WHERE "Id"=oid;
 UPDATE bom_order_line SET "Quantity"=3 WHERE "OrderId"=oid;
 IF EXISTS(SELECT 1 FROM bom_order_line WHERE "OrderId"=oid AND ("TotalCost" IS NOT NULL OR "CalculatedAt" IS NOT NULL)) THEN RAISE EXCEPTION 'SQL update retained stale cost'; END IF;
 SET CONSTRAINTS ALL IMMEDIATE;
 SET CONSTRAINTS ALL DEFERRED;
 -- The flag is copied with the same snapshot policy as the other settings.
 INSERT INTO class_node("Name","ShortName","IsTerminal","SortOrder") VALUES('SQL inheritance root','sql_t7_inherit',false,0) RETURNING "Id" INTO r;
 INSERT INTO class_parameter("ClassNodeId","ParameterDefinitionId","SortOrder","IsRequired","IsInherited","IsConfiguration") VALUES(r,definition,0,false,false,true);
 INSERT INTO class_node("Name","ShortName","IsTerminal","SortOrder","ParentId") VALUES('SQL inheritance child','sql_t7_child',true,0,r) RETURNING "Id" INTO child;
 SELECT "Id" INTO inherited FROM class_parameter WHERE "ClassNodeId"=child AND "ParameterDefinitionId"=definition AND "IsConfiguration" AND "IsInherited";
 IF inherited IS NULL THEN RAISE EXCEPTION 'Configuration flag not inherited'; END IF;
 UPDATE class_parameter SET "IsConfiguration"=false WHERE "Id"=inherited;
 PERFORM inherit_class_parameters(child);
 IF (SELECT "IsConfiguration" FROM class_parameter WHERE "Id"=inherited) THEN RAISE EXCEPTION 'Local snapshot overwritten'; END IF;
 RAISE NOTICE 'Task7 SQL: schema, types, atomicity, immutable variants, foreign keys, order agreement, token, cost reset and inheritance passed';
END $$;
ROLLBACK;
