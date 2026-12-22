import { type NextRequest, NextResponse } from "next/server";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

type RouteContext = {
  params: Promise<{ path?: string[] }>;
};

function resolveBackendUrl(): string {
  if (process.env.PALIMPSEST_BACKEND_URL?.trim()) {
    return process.env.PALIMPSEST_BACKEND_URL.trim().replace(/\/+$/, "");
  }
  const port = process.env.PALIMPSEST_BACKEND_PORT?.trim() || "8765";
  return `http://127.0.0.1:${port}`;
}

function buildAllowedOrigins(): Set<string> {
  const frontendPort = process.env.PALIMPSEST_FRONTEND_PORT?.trim() || "3000";
  const raw =
    process.env.PALIMPSEST_ALLOWED_ORIGINS ??
    "http://127.0.0.1:3000,http://localhost:3000,http://127.0.0.1:3001";
  const origins = new Set(
    raw
      .split(",")
      .map((item) => item.trim())
      .filter(Boolean)
  );
  origins.add(`http://127.0.0.1:${frontendPort}`);
  origins.add(`http://localhost:${frontendPort}`);
  return origins;
}

async function proxy(request: NextRequest, context: RouteContext) {
  const { path = [] } = await context.params;
  if (!["api", "auth", "health"].includes(path[0]) || path.some((segment) => segment === "..")) {
    return NextResponse.json({ detail: "Not found" }, { status: 404 });
  }
  if (!["GET", "HEAD"].includes(request.method)) {
    const allowed = buildAllowedOrigins();
    const origin = request.headers.get("origin") ?? "";
    if (!allowed.has(origin)) {
      return NextResponse.json(
        {
          detail: `请求来源（${origin || "空 Origin"}）未在 PALIMPSEST_ALLOWED_ORIGINS 白名单中。`
        },
        { status: 403 }
      );
    }
  }
  const backendUrl = resolveBackendUrl();
  const encodedPath = path.map((segment) => encodeURIComponent(segment)).join("/");
  const target = `${backendUrl}/${encodedPath}${request.nextUrl.search}`;
  const headers = new Headers();
  headers.set("Accept-Encoding", "identity");
  const session = request.cookies.get("palimpsest_session");
  if (session) headers.set("Cookie", `palimpsest_session=${encodeURIComponent(session.value)}`);
  if (request.headers.get("origin")) headers.set("Origin", request.headers.get("origin")!);
  for (const name of ["range", "if-range"]) {
    const value = request.headers.get(name);
    if (value) headers.set(name, value);
  }
  const contentType = request.headers.get("content-type");
  if (contentType) {
    headers.set("content-type", contentType);
  }

  let response: Response;
  try {
    response = await fetch(target, {
      method: request.method,
      headers,
      body: request.method === "GET" || request.method === "HEAD" ? undefined : request.body,
      cache: "no-store",
      duplex: "half"
    } as RequestInit);
  } catch {
    return NextResponse.json(
      {
        detail: `无法连接本地后端服务（${backendUrl}），请确认后端已启动且端口配置一致。`
      },
      { status: 502 }
    );
  }

  const responseHeaders = new Headers();
  responseHeaders.set("Cache-Control", "private, no-store");
  responseHeaders.set("Vary", "Cookie, Origin, Accept-Encoding");
  for (const key of [
    "set-cookie",
    "clear-site-data",
    "content-disposition",
    "content-length",
    "content-range",
    "accept-ranges",
    "etag",
    "last-modified"
  ]) {
    const value = response.headers.get(key);
    if (value) responseHeaders.set(key, value);
  }
  responseHeaders.set("content-type", response.headers.get("content-type") ?? "application/json");
  const acceptsGzip = (request.headers.get("accept-encoding") ?? "").split(",").some((entry) => {
    const [encoding, ...parameters] = entry.trim().toLowerCase().split(";");
    const quality = parameters.find((parameter) => parameter.trim().startsWith("q="));
    return encoding === "gzip" && (!quality || Number(quality.trim().slice(2)) > 0);
  });
  let body = response.body;
  if (
    body &&
    response.ok &&
    path[0] === "api" &&
    acceptsGzip &&
    responseHeaders.get("content-type")?.includes("application/json") &&
    Number(response.headers.get("content-length")) >= 1024
  ) {
    body = body.pipeThrough(new CompressionStream("gzip"));
    responseHeaders.set("content-encoding", "gzip");
    responseHeaders.delete("content-length");
  }
  return new NextResponse(body, {
    status: response.status,
    headers: responseHeaders
  });
}

export async function GET(request: NextRequest, context: RouteContext) {
  return proxy(request, context);
}

export async function POST(request: NextRequest, context: RouteContext) {
  return proxy(request, context);
}

export async function PUT(request: NextRequest, context: RouteContext) {
  return proxy(request, context);
}
