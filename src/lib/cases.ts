export const CASE_STATUSES = [
  { value: "open", label: "Open" },
  { value: "in_progress", label: "In progress" },
  { value: "hearing_scheduled", label: "Hearing scheduled" },
  { value: "judgment_reserved", label: "Judgment reserved" },
  { value: "appeal", label: "In appeal" },
  { value: "disposed", label: "Disposed" },
  { value: "closed", label: "Closed" },
] as const;

export const CASE_TYPES = [
  "Civil",
  "Criminal",
  "Writ",
  "Appeal",
  "Arbitration",
  "Land",
  "Rent Control",
  "Revenue",
  "Consumer",
  "Other",
] as const;

export const PRIORITIES = ["low", "medium", "high"] as const;

export function statusLabel(value: string): string {
  return CASE_STATUSES.find((s) => s.value === value)?.label ?? value;
}

export function formatDate(value: string | null | undefined): string {
  if (!value) return "—";
  const d = new Date(value.length === 10 ? `${value}T00:00:00` : value);
  if (Number.isNaN(d.getTime())) return "—";
  return d.toLocaleDateString("en-IN", { day: "2-digit", month: "short", year: "numeric" });
}
