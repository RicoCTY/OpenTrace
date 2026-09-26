export class AppError extends Error {
  constructor(
    readonly code: string,
    message: string,
    readonly status = 400,
    readonly details?: unknown,
  ) {
    super(message);
    this.name = "AppError";
  }
}

export function toErrorResponse(err: unknown): Response {
  const { corsHeaders } = { corsHeaders: {
    "Access-Control-Allow-Origin": "*",
    "Content-Type": "application/json",
  } };

  if (err instanceof AppError) {
    return new Response(
      JSON.stringify({ error: err.code, message: err.message, details: err.details }),
      { status: err.status, headers: corsHeaders },
    );
  }

  console.error(err);
  return new Response(
    JSON.stringify({ error: "internal_error", message: "Unexpected error" }),
    { status: 500, headers: corsHeaders },
  );
}
