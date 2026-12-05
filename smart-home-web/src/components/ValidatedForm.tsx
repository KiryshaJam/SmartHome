import { Children, cloneElement, isValidElement, useId, useState, type FormHTMLAttributes, type ReactNode } from "react";

type Control = HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement;
const isControl = (target: EventTarget | null): target is Control =>
  target instanceof HTMLInputElement || target instanceof HTMLSelectElement || target instanceof HTMLTextAreaElement;

function validationMessage(field: Control): string {
  if (!field.willValidate || field.dataset.validation === "custom") return "";
  if (field.validity.valueMissing || (field.required && !field.value.trim())) return "Заполните обязательное поле.";
  if (field.validity.badInput) return "Введите число.";
  if (field.validity.rangeUnderflow) return `Значение должно быть не меньше ${(field as HTMLInputElement).min}.`;
  if (field.validity.rangeOverflow) return `Значение должно быть не больше ${(field as HTMLInputElement).max}.`;
  if (field.validity.stepMismatch) return (field as HTMLInputElement).step === "1" ? "Введите целое число." : "Введите значение с допустимым шагом.";
  if (field.validity.typeMismatch) return "Введите значение в правильном формате.";
  if (field.validity.tooLong) return "Сократите значение поля.";
  if (!field.validity.valid) return "Проверьте значение поля.";
  return "";
}

/** Keeps HTML constraints while rendering validation in the application's field style. */
export function ValidatedForm({ children, onSubmit, onBlurCapture, onInputCapture, ...props }: FormHTMLAttributes<HTMLFormElement>) {
  const prefix = useId();
  const [errors, setErrors] = useState<Record<string, string>>({});
  function update(target: EventTarget | null) {
    if (!isControl(target)) return;
    const key = target.dataset.validationKey;
    if (key) setErrors(current => ({ ...current, [key]: validationMessage(target) }));
  }
  function fields(nodes: ReactNode, path = ""): ReactNode {
    return Children.map(nodes, (node, index) => {
      if (!isValidElement<{ children?: ReactNode; [key: string]: unknown }>(node)) return node;
      const key = `${path}.${node.key ?? index}`;
      if (typeof node.type === "string" && ["input", "select", "textarea"].includes(node.type)) {
        const error = errors[key];
        const errorId = `${prefix}-${key}`;
        return <>{cloneElement(node, {
          autoComplete: "off",
          "data-validation-key": key,
          "aria-invalid": error ? true : node.props["aria-invalid"],
          "aria-describedby": [node.props["aria-describedby"], error ? errorId : null].filter(Boolean).join(" ") || undefined,
        })}{error && <span id={errorId} className="field-error" role="alert">{error}</span>}</>;
      }
      return node.props.children === undefined ? node : cloneElement(node, {}, fields(node.props.children, key));
    });
  }
  return <form {...props} noValidate autoComplete="off"
    onBlurCapture={e => { update(e.target); onBlurCapture?.(e); }}
    onInputCapture={e => { update(e.target); onInputCapture?.(e); }}
    onSubmit={e => {
      const next: Record<string, string> = {};
      let first: Control | undefined;
      for (const field of Array.from(e.currentTarget.elements)) {
        if (!isControl(field)) continue;
        const message = validationMessage(field);
        if (message) {
          const key = field.dataset.validationKey;
          if (key) next[key] = message;
          first ??= field;
        }
      }
      setErrors(next);
      if (first) { e.preventDefault(); first.focus(); return; }
      onSubmit?.(e);
    }}>
    {fields(children)}
  </form>;
}
