import type { SpecParam } from "./BomPanel";

export interface ConfigurationPredicate {
  definitionId: number;
  operator: string;
  value: string | number | null;
}

export type ConfigurationGroups = ConfigurationPredicate[][];

export function ConfigurationGroupEditor({ groups, parameters, onChange }: {
  groups: ConfigurationGroups;
  parameters: SpecParam[];
  onChange: (groups: ConfigurationGroups) => void;
}) {
  const addPredicate = (): ConfigurationPredicate => ({
    definitionId: parameters[0]?.definitionId ?? 0,
    operator: "=",
    value: null,
  });

  return (
    <div className="bom-form">
      <p className="hint">Должны выполняться все условия хотя бы в одной группе.</p>
      {groups.map((group, groupIndex) => (
        <fieldset className="card-nested bom-form" key={groupIndex}>
          <legend>Группа {groupIndex + 1} · все условия</legend>
          {group.map((predicate, index) => {
            const parameter = parameters.find(p => p.definitionId === predicate.definitionId);
            const operators = parameter?.type === 3 || parameter?.type === 5
              ? ["=", "!="] : ["=", "!=", "<", "<=", ">", ">="];
            const update = (value: ConfigurationPredicate) => onChange(groups.map((g, j) =>
              j === groupIndex ? g.map((p, i) => i === index ? value : p) : g));
            const datetime = parameter?.type === 4;
            const numeric = parameter?.type === 1 || parameter?.type === 2;

            return (
              <div className="bom-grid" key={index}>
                <label>
                  Параметр
                  <select className="input" value={parameter ? predicate.definitionId : ""}
                    onChange={event => update({ definitionId: Number(event.target.value), operator: "=", value: null })}>
                    <option value="" disabled>Выберите параметр</option>
                    {parameters.map(p => <option key={p.definitionId} value={p.definitionId}>{p.name}</option>)}
                  </select>
                </label>
                <label>
                  Оператор
                  <select className="input" value={predicate.operator}
                    onChange={event => update({ ...predicate, operator: event.target.value })}>
                    {operators.map(operator => <option key={operator} value={operator}>{operator === "!=" ? "≠" : operator}</option>)}
                  </select>
                </label>
                <label>
                  {datetime ? "Значение (UTC)" : "Значение"}
                  {parameter?.type === 5 ? (
                    <select className="input" value={predicate.value ?? ""}
                      onChange={event => update({ ...predicate, value: event.target.value ? Number(event.target.value) : null })}>
                      <option value="">Выберите значение</option>
                      {parameter.enumIds.map(id => <option key={id} value={id}>{parameter.enumLabels?.[id] ?? id}</option>)}
                    </select>
                  ) : (
                    <input autoComplete="off" className="input" type={datetime ? "datetime-local" : numeric ? "number" : "text"}
                      step={parameter?.type === 1 ? 1 : "any"} min={parameter?.min ?? undefined} max={parameter?.max ?? undefined}
                      disabled={!parameter} value={datetime ? String(predicate.value ?? "").replace(/Z$/, "") : predicate.value ?? ""}
                      onChange={event => {
                        const value = event.target.value;
                        update({ ...predicate, value: value === "" ? null : numeric ? Number(value) : datetime ? value + "Z" : value });
                      }} />
                  )}
                </label>
                <button type="button" className="btn-ghost" disabled={group.length === 1}
                  onClick={() => { if (window.confirm(`Удалить условие ${index + 1} из группы ${groupIndex + 1}?\nИзменение вступит в силу после сохранения спецификации.`)) onChange(groups.map((g, j) => j === groupIndex ? g.filter((_, i) => i !== index) : g)); }}>
                  Удалить условие
                </button>
              </div>
            );
          })}
          <div className="bom-grid">
            <button type="button" className="btn-secondary" disabled={!parameters.length || group.length >= 100}
              onClick={() => onChange(groups.map((g, j) => j === groupIndex ? [...g, addPredicate()] : g))}>
              Добавить условие
            </button>
            <button type="button" className="btn-ghost" disabled={groups.length === 1}
              onClick={() => { if (window.confirm(`Удалить группу ${groupIndex + 1} со всеми её условиями?\nИзменение вступит в силу после сохранения спецификации.`)) onChange(groups.filter((_, j) => j !== groupIndex)); }}>Удалить группу</button>
          </div>
        </fieldset>
      ))}
      <button type="button" className="btn-secondary" disabled={!parameters.length || groups.length >= 100}
        onClick={() => onChange([...groups, [addPredicate()]])}>Добавить группу</button>
    </div>
  );
}
