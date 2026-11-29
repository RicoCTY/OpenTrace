import { AppError } from "./errors.ts";

export type ModelFamily = "gpt-4.1" | "gpt-5";

export type ResponsesRequest = {
  model?: string;
  input: unknown;
  instructions?: string;
  text?: {
    format: {
      type: "json_schema";
      name: string;
      strict: boolean;
      schema: Record<string, unknown>;
    };
  };
  temperature?: number;
  reasoning?: { effort?: string };
  store: false;
};

export type ResponsesResult = {
  output_text: string;
  usage?: {
    input_tokens?: number;
    output_tokens?: number;
    total_tokens?: number;
  };
  raw: unknown;
};

function endpointBase(): string {
  const endpoint = Deno.env.get("AZURE_OPENAI_ENDPOINT");
  if (!endpoint) throw new AppError("misconfigured", "AZURE_OPENAI_ENDPOINT missing", 500);
  return endpoint.replace(/\/$/, "");
}

function deployment(): string {
  return Deno.env.get("AZURE_OPENAI_DEPLOYMENT") ?? "itinerary-primary";
}

function apiKey(): string {
  const key = Deno.env.get("AZURE_OPENAI_KEY");
  if (!key) throw new AppError("misconfigured", "AZURE_OPENAI_KEY missing", 500);
  return key;
}

export function detectModelFamily(modelName: string): ModelFamily {
  if (modelName.startsWith("gpt-5")) return "gpt-5";
  return "gpt-4.1";
}

export function modelFamilyParams(family: ModelFamily): Partial<ResponsesRequest> {
  if (family === "gpt-5") {
    return { reasoning: { effort: "low" } };
  }
  return { temperature: 0.4 };
}

async function sleep(ms: number) {
  await new Promise((r) => setTimeout(r, ms));
}

export async function callResponsesApi(
  body: ResponsesRequest,
  opts: { timeoutMs?: number; retries?: number } = {},
): Promise<ResponsesResult> {
  const timeoutMs = opts.timeoutMs ?? 25_000;
  const retries = opts.retries ?? 1;
  const url = `${endpointBase()}/openai/v1/responses`;

  let lastError: unknown;
  for (let attempt = 0; attempt <= retries; attempt++) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    try {
      const res = await fetch(url, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "api-key": apiKey(),
        },
        body: JSON.stringify({
          ...body,
          model: body.model ?? deployment(),
          store: false,
        }),
        signal: controller.signal,
      });

      if ((res.status === 429 || res.status >= 500) && attempt < retries) {
        await sleep(500 * (attempt + 1));
        continue;
      }

      if (!res.ok) {
        const text = await res.text();
        throw new AppError("azure_error", `Azure Responses API ${res.status}`, 502, text);
      }

      const json = await res.json() as {
        output_text?: string;
        output?: Array<{ content?: Array<{ type?: string; text?: string }> }>;
        usage?: ResponsesResult["usage"];
      };

      let outputText = json.output_text ?? "";
      if (!outputText && Array.isArray(json.output)) {
        for (const item of json.output) {
          for (const part of item.content ?? []) {
            if (part.type === "output_text" && part.text) {
              outputText += part.text;
            }
          }
        }
      }

      return { output_text: outputText, usage: json.usage, raw: json };
    } catch (err) {
      lastError = err;
      if (attempt < retries) {
        await sleep(500 * (attempt + 1));
        continue;
      }
    } finally {
      clearTimeout(timer);
    }
  }

  if (lastError instanceof AppError) throw lastError;
  throw new AppError("azure_timeout", "Azure Responses API failed", 504, String(lastError));
}
