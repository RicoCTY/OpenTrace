import { AppError } from "./errors.ts";

export type SafetySeverity = "low" | "medium" | "high";

export type TextSafetyResult = {
  severity: SafetySeverity;
  categories: Record<string, number>;
  blocked: boolean;
};

function endpoint(): string {
  const value = Deno.env.get("CONTENT_SAFETY_ENDPOINT");
  if (!value) throw new AppError("misconfigured", "CONTENT_SAFETY_ENDPOINT missing", 500);
  return value.replace(/\/$/, "");
}

function key(): string {
  const value = Deno.env.get("CONTENT_SAFETY_KEY");
  if (!value) throw new AppError("misconfigured", "CONTENT_SAFETY_KEY missing", 500);
  return value;
}

function mapSeverity(score: number): SafetySeverity {
  if (score >= 6) return "high";
  if (score >= 4) return "medium";
  return "low";
}

export async function analyzeText(text: string): Promise<TextSafetyResult> {
  const res = await fetch(
    `${endpoint()}/contentsafety/text:analyze?api-version=2024-09-01`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Ocp-Apim-Subscription-Key": key(),
      },
      body: JSON.stringify({
        text,
        categories: ["Hate", "SelfHarm", "Sexual", "Violence"],
        outputType: "FourSeverityLevels",
      }),
    },
  );

  if (!res.ok) {
    const body = await res.text();
    throw new AppError("content_safety_error", "Content Safety failed", 502, body);
  }

  const json = await res.json() as {
    categoriesAnalysis?: Array<{ category: string; severity: number }>;
  };

  const categories: Record<string, number> = {};
  let max = 0;
  for (const row of json.categoriesAnalysis ?? []) {
    categories[row.category] = row.severity;
    max = Math.max(max, row.severity);
  }

  const severity = mapSeverity(max);
  return {
    severity,
    categories,
    blocked: severity === "high",
  };
}

export async function analyzeWithPromptShields(
  userPrompt: string,
  documents: string[] = [],
): Promise<{ attackDetected: boolean }> {
  try {
    const res = await fetch(
      `${endpoint()}/contentsafety/text:shieldPrompt?api-version=2024-09-01`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Ocp-Apim-Subscription-Key": key(),
        },
        body: JSON.stringify({ userPrompt, documents }),
      },
    );
    if (!res.ok) return { attackDetected: false };
    const json = await res.json() as {
      userPromptAnalysis?: { attackDetected?: boolean };
    };
    return { attackDetected: !!json.userPromptAnalysis?.attackDetected };
  } catch {
    return { attackDetected: false };
  }
}
