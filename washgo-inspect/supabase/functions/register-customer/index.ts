import {
  corsHeaders,
  hashPin,
  isE164Phone,
  jsonResponse,
  normalizePhone,
  readJson,
  serviceClient,
} from "../_shared/http.ts";

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse(405, { error: "Method not allowed." });
  }

  const authorization = request.headers.get("Authorization");
  const accessToken = authorization?.match(/^Bearer (.+)$/i)?.[1];
  if (!accessToken) {
    return jsonResponse(401, { error: "Phone verification required." });
  }

  const body = await readJson(request);
  const phone = body?.phone;
  const pin = body?.pin;
  const fullName = typeof body?.fullName === "string"
    ? body.fullName.trim()
    : "";
  const preferredLanguage = body?.preferredLanguage;
  if (
    !isE164Phone(phone) ||
    typeof pin !== "string" ||
    !/^\d{4,12}$/.test(pin) ||
    fullName.length > 120 ||
    !["ar", "tr", "en", "fr"].includes(String(preferredLanguage))
  ) {
    return jsonResponse(400, { error: "Invalid customer registration." });
  }

  const supabase = serviceClient();
  const { data: authData, error: authError } = await supabase.auth.getUser(
    accessToken,
  );
  const authenticatedUser = authData.user;
  if (
    authError ||
    !authenticatedUser ||
    normalizePhone(authenticatedUser.phone) !== phone ||
    !authenticatedUser.phone_confirmed_at
  ) {
    return jsonResponse(403, { error: "Phone verification required." });
  }

  const pinPepper = Deno.env.get("PIN_PEPPER");
  if (!pinPepper) {
    return jsonResponse(500, { error: "PIN storage is not configured." });
  }
  const { data: user, error } = await supabase
    .from("users")
    .upsert(
      {
        phone,
        full_name: fullName || "Customer",
        preferred_language: preferredLanguage,
        has_app: true,
        password_pin_hash: await hashPin(pin, pinPepper),
        password_pin: null,
      },
      { onConflict: "phone" },
    )
    .select("id, phone, full_name")
    .single();
  if (error) {
    console.error("Could not register customer.", error.message);
    return jsonResponse(500, { error: "Could not register customer." });
  }
  return jsonResponse(200, { user });
});
