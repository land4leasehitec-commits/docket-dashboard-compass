// Client-safe helpers for the PDF library: language folders, storage paths and text chunking.
export const LANGUAGES = [
  "english",
  "hindi",
  "bengali",
  "gujarati",
  "marathi",
  "punjabi",
  "tamil",
  "telugu",
  "kannada",
  "malayalam",
  "odia",
  "assamese",
  "urdu",
] as const;

export type Language = (typeof LANGUAGES)[number];

export const MAX_PDF_BYTES = 15 * 1024 * 1024;

export function isLanguage(value: string): value is Language {
  return (LANGUAGES as readonly string[]).includes(value);
}

export function languageLabel(language: string): string {
  return language.charAt(0).toUpperCase() + language.slice(1);
}

/** incoming/<language>/file.pdf decides the language; otherwise a language word in the file name; otherwise English. */
export function languageFromPath(path: string): Language {
  const parts = path.toLowerCase().split("/");
  if (parts[0] === "incoming" && parts.length >= 3) {
    const folder = parts[1] ?? "";
    if (isLanguage(folder)) return folder;
  }
  const fileName = parts.at(-1) ?? "";
  for (const language of LANGUAGES) {
    if (language !== "english" && fileName.includes(language)) return language;
  }
  return "english";
}

export function safeFileName(name: string): string {
  const cleaned = name
    .normalize("NFKD")
    .replace(/[^\w.\- ]+/g, "")
    .trim()
    .replace(/\s+/g, "_")
    .slice(0, 120);
  const base = cleaned.replace(/\.pdf$/i, "") || "document";
  return `${base}.pdf`;
}

/** Every upload lands in incoming/<language>/, the same layout as the GitHub PDF folder. */
export function buildIncomingPath(language: Language, fileName: string, stamp: string): string {
  return `incoming/${language}/${stamp}-${safeFileName(fileName)}`;
}

export function chunkText(text: string, size = 1200, overlap = 150): string[] {
  const clean = text.replace(/\r/g, "").replace(/[ \t]+/g, " ").replace(/\n{3,}/g, "\n\n").trim();
  if (!clean) return [];
  const step = Math.max(1, size - overlap);
  const chunks: string[] = [];
  for (let start = 0; start < clean.length; start += step) {
    const piece = clean.slice(start, start + size).trim();
    if (piece) chunks.push(piece);
    if (start + size >= clean.length) break;
  }
  return chunks;
}
