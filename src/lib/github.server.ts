// The company PDF library on GitHub. Calls go through the Lovable connector gateway.
const GATEWAY_URL = "https://connector-gateway.lovable.dev/github";
export const GITHUB_OWNER = "land4leasehitec-commits";
export const GITHUB_REPO = "company-document-library";
const REPO_PATH = `repos/${GITHUB_OWNER}/${GITHUB_REPO}`;

function gatewayHeaders(extra?: Record<string, string>): Record<string, string> {
  const lovableKey = process.env["LOVABLE_API_KEY"];
  const githubKey = process.env["GITHUB_API_KEY"];
  if (!lovableKey || !githubKey) throw new Error("GitHub is not connected to this app");
  return {
    Accept: "application/vnd.github+json",
    Authorization: `Bearer ${lovableKey}`,
    "X-Connection-Api-Key": githubKey,
    ...extra,
  };
}

async function failure(response: Response): Promise<Error> {
  const body = await response.text();
  console.error(`GitHub request failed [${response.status}]: ${body}`);
  return new Error(`GitHub request failed [${response.status}]: ${body.slice(0, 300)}`);
}

export type GithubPdf = { path: string; sha: string; size: number };

export async function listGithubPdfs(): Promise<GithubPdf[]> {
  const response = await fetch(`${GATEWAY_URL}/${REPO_PATH}/git/trees/HEAD?recursive=1`, {
    headers: gatewayHeaders(),
  });
  if (!response.ok) throw await failure(response);
  const data = (await response.json()) as {
    tree?: { path?: string; type?: string; sha?: string; size?: number }[];
  };
  const files: GithubPdf[] = [];
  for (const entry of data.tree ?? []) {
    if (entry.type === "blob" && entry.path && entry.sha && /\.pdf$/i.test(entry.path)) {
      files.push({ path: entry.path, sha: entry.sha, size: entry.size ?? 0 });
    }
  }
  return files;
}

export async function downloadGithubBlob(sha: string): Promise<Uint8Array> {
  const response = await fetch(`${GATEWAY_URL}/${REPO_PATH}/git/blobs/${sha}`, {
    headers: gatewayHeaders({ Accept: "application/vnd.github.raw" }),
  });
  if (!response.ok) throw await failure(response);
  return new Uint8Array(await response.arrayBuffer());
}

export async function putGithubFile(path: string, base64: string, message: string): Promise<string> {
  const encodedPath = path.split("/").map(encodeURIComponent).join("/");
  const response = await fetch(`${GATEWAY_URL}/${REPO_PATH}/contents/${encodedPath}`, {
    method: "PUT",
    headers: gatewayHeaders({ "Content-Type": "application/json" }),
    body: JSON.stringify({ message, content: base64 }),
  });
  if (!response.ok) throw await failure(response);
  const data = (await response.json()) as { content?: { sha?: string } };
  return data.content?.sha ?? "";
}
