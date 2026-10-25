import { GetObjectCommand, PutObjectCommand, S3Client } from "npm:@aws-sdk/client-s3@3.1156.0";
import { getSignedUrl } from "npm:@aws-sdk/s3-request-presigner@3.1156.0";
import {
  authenticate,
  corsHeadersFor,
  createAdminClient,
  GENERIC_ERROR,
  HttpError,
  jsonResponder,
  parseAllowedOrigins,
  readJson,
} from "../_shared/http.ts";
import { buildUploadKey, canRead, parseStorageRequest } from "./validate.ts";

// Secrets (supabase secrets set ...): B2_ACCESS_KEY_ID, B2_SECRET_ACCESS_KEY, B2_BUCKET_NAME,
// B2_REGION (e.g. us-west-004) and optionally B2_ENDPOINT, ALLOWED_ORIGINS.
// The B2 key should be an application key restricted to this one bucket.
const ALLOWED_ORIGINS = parseAllowedOrigins(Deno.env.get("ALLOWED_ORIGINS"));
const UPLOAD_URL_TTL = 10 * 60; // seconds
const DOWNLOAD_URL_TTL = 10 * 60;

function s3Client(): { client: S3Client; bucket: string } {
  const accessKeyId = Deno.env.get("B2_ACCESS_KEY_ID");
  const secretAccessKey = Deno.env.get("B2_SECRET_ACCESS_KEY");
  const bucket = Deno.env.get("B2_BUCKET_NAME");
  const region = Deno.env.get("B2_REGION") ?? "us-west-004";
  if (!accessKeyId || !secretAccessKey || !bucket) {
    console.error("B2_ACCESS_KEY_ID / B2_SECRET_ACCESS_KEY / B2_BUCKET_NAME missing");
    throw new HttpError(503, "File storage is not available right now.");
  }
  const rawEndpoint = Deno.env.get("B2_ENDPOINT") ?? `s3.${region}.backblazeb2.com`;
  const endpoint = rawEndpoint.startsWith("http") ? rawEndpoint : `https://${rawEndpoint}`;
  const client = new S3Client({
    endpoint,
    region,
    credentials: { accessKeyId, secretAccessKey },
    // Backblaze does not accept the optional checksums newer SDKs add by default.
    requestChecksumCalculation: "WHEN_REQUIRED",
    responseChecksumValidation: "WHEN_REQUIRED",
  });
  return { client, bucket };
}

Deno.serve(async (req) => {
  const cors = corsHeadersFor(req.headers.get("Origin"), ALLOWED_ORIGINS);
  const json = jsonResponder(cors);
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "POST") return json(405, { error: "Method not allowed" });

  try {
    const admin = createAdminClient();
    const user = await authenticate(req, admin);
    const request = parseStorageRequest(await readJson(req, 4 * 1024));
    const { client, bucket } = s3Client();

    if (request.action === "upload") {
      const key = buildUploadKey(user.id, request.kind, request.filename, Date.now());
      // The type and exact size are part of the signature, so the upload must match what was declared.
      const url = await getSignedUrl(
        client,
        new PutObjectCommand({
          Bucket: bucket,
          Key: key,
          ContentType: request.contentType,
          ContentLength: request.size,
        }),
        { expiresIn: UPLOAD_URL_TTL, signableHeaders: new Set(["content-type", "content-length"]) },
      );
      return json(200, {
        key,
        url,
        method: "PUT",
        headers: { "Content-Type": request.contentType, "Content-Length": String(request.size) },
        expiresIn: UPLOAD_URL_TTL,
      });
    }

    if (!canRead(user.id, request.key)) {
      // Same answer whether the file exists or not, so keys can't be probed.
      throw new HttpError(403, "You don't have access to that file.");
    }
    const url = await getSignedUrl(client, new GetObjectCommand({ Bucket: bucket, Key: request.key }), {
      expiresIn: DOWNLOAD_URL_TTL,
    });
    return json(200, { key: request.key, url, expiresIn: DOWNLOAD_URL_TTL });
  } catch (error) {
    if (error instanceof HttpError) return json(error.status, { error: error.message });
    console.error("storage-presign failed", error);
    return json(500, { error: GENERIC_ERROR });
  }
});
