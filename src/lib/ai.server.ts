import { generateEmbeddings, streamResponse } from "@lovable.dev/ai-gateway";

const EMBEDDING_MODEL = "google/gemini-embedding-2" as const;
const TEXT_MODEL = "openai/gpt-6.1-sol" as const;

export type DocumentAnalysis = {
  sender: string;
  subject: string;
  document_date: string;
  summary: string;
  parties: string[];
  amounts: string[];
  action_items: string[];
  full_text: string;
};

async function collectText(stream: AsyncIterable<{ type: string; delta?: unknown }>): Promise<string> {
  let text = "";
  let completed = false;
  for await (const event of stream) {
    if (event.type === "response.output_text.delta" && typeof event.delta === "string") {
      text += event.delta;
    }
    if (event.type === "response.completed") completed = true;
  }
  if (!completed) throw new Error("The AI answer was cut short");
  return text;
}

export async function embedTexts(texts: string[]): Promise<number[][]> {
  const vectors: number[][] = [];
  const batchSize = 40;
  for (let i = 0; i < texts.length; i += batchSize) {
    const result = await generateEmbeddings({
      model: EMBEDDING_MODEL,
      input: texts.slice(i, i + batchSize),
    });
    for (const item of result.data) vectors.push(item.embedding as number[]);
  }
  return vectors;
}

const ANALYSIS_SCHEMA = {
  type: "object",
  properties: {
    sender: { type: "string" },
    subject: { type: "string" },
    document_date: { type: "string" },
    summary: { type: "string" },
    parties: { type: "array", items: { type: "string" } },
    amounts: { type: "array", items: { type: "string" } },
    action_items: { type: "array", items: { type: "string" } },
    full_text: { type: "string" },
  },
  required: [
    "sender",
    "subject",
    "document_date",
    "summary",
    "parties",
    "amounts",
    "action_items",
    "full_text",
  ],
  additionalProperties: false,
} as const;

const ANALYSIS_RULES = `You read legal and business documents for an Indian law office (English and Indian languages such as Telugu and Hindi).
Return JSON:
- sender: who issued or sent the document (court, authority, advocate, person). "" if unclear.
- subject: one line saying what the document is about, in English.
- document_date: the document's own date as YYYY-MM-DD, or "" if none is stated.
- summary: 3 to 6 sentences in English covering what it is, the parties, what was decided or asked, and important dates.
- parties: names of people, companies, courts and authorities involved.
- amounts: money amounts with what they are for.
- action_items: things someone must do, with deadlines when stated.
Use only what the document says. Never invent names, dates or amounts.`;

function parseAnalysis(raw: string): DocumentAnalysis {
  const parsed = JSON.parse(raw) as DocumentAnalysis;
  return {
    sender: parsed.sender ?? "",
    subject: parsed.subject ?? "",
    document_date: parsed.document_date ?? "",
    summary: parsed.summary ?? "",
    parties: parsed.parties ?? [],
    amounts: parsed.amounts ?? [],
    action_items: parsed.action_items ?? [],
    full_text: parsed.full_text ?? "",
  };
}

export async function analyzeDocumentText(fileName: string, text: string): Promise<DocumentAnalysis> {
  const stream = await streamResponse({
    model: TEXT_MODEL,
    input: [
      { role: "system", content: `${ANALYSIS_RULES}\n- full_text: always "".` },
      { role: "user", content: `File name: ${fileName}\n\nDocument text:\n${text.slice(0, 60000)}` },
    ],
    text: { format: { type: "json_schema", name: "document_analysis", strict: true, schema: ANALYSIS_SCHEMA } },
  });
  return parseAnalysis(await collectText(stream));
}

/** For scanned PDFs with no text layer: the model reads the pages itself. */
export async function analyzeScannedPdf(fileName: string, base64: string): Promise<DocumentAnalysis> {
  const stream = await streamResponse({
    model: TEXT_MODEL,
    input: [
      {
        role: "system",
        content: `${ANALYSIS_RULES}\n- full_text: the complete text of the document transcribed in its original language and script, page by page.`,
      },
      {
        role: "user",
        content: [
          { type: "input_text", text: `File name: ${fileName}. This PDF is a scan; read every page.` },
          { type: "input_file", filename: fileName, file_data: `data:application/pdf;base64,${base64}` },
        ],
      },
    ],
    text: { format: { type: "json_schema", name: "document_analysis", strict: true, schema: ANALYSIS_SCHEMA } },
  });
  return parseAnalysis(await collectText(stream));
}

export async function answerFromPassages(
  question: string,
  passages: { file_name: string; content: string }[],
): Promise<string> {
  const context = passages
    .map((p, i) => `[${i + 1}] ${p.file_name}\n${p.content}`)
    .join("\n\n---\n\n");
  const stream = await streamResponse({
    model: TEXT_MODEL,
    input: [
      {
        role: "system",
        content:
          "You answer questions for a law office using only the numbered passages from its own documents. Cite passages like [1]. If the passages do not contain the answer, say so plainly. Answer in the language of the question. Do not give legal advice beyond what the documents state.",
      },
      { role: "user", content: `Passages:\n\n${context}\n\nQuestion: ${question}` },
    ],
  });
  return collectText(stream);
}

export async function summarizeCase(brief: string): Promise<string> {
  const stream = await streamResponse({
    model: TEXT_MODEL,
    input: [
      {
        role: "system",
        content:
          "Write a case status note for a law office in plain English: one short paragraph on what the case is about, then bullet points for current stage, last hearing outcome, next date and step, key documents, and open action items. Use only the facts given; write 'Not recorded' where a fact is missing.",
      },
      { role: "user", content: brief },
    ],
  });
  return collectText(stream);
}
