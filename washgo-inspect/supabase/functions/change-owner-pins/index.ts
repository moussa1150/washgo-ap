import {
  corsHeaders,
  hashPin,
  jsonResponse,
  readJson,
  serviceClient,
  verifyPinHash,
} from "../_shared/http.ts";

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse(405, { error: "Method not allowed." });
  }

  const body = await readJson(request);
  const washId = body?.washId;
  const currentPin = body?.currentPin;
  const ownerPin = body?.ownerPin;
  const staffPin = body?.staffPin;
  if (
    typeof washId !== "string" ||
    !uuidPattern.test(washId) ||
    typeof currentPin !== "string" ||
    !/^\d{4,12}$/.test(currentPin) ||
    (ownerPin !== undefined &&
      (typeof ownerPin !== "string" || !/^\d{4,12}$/.test(ownerPin))) ||
    (staffPin !== undefined &&
      (typeof staffPin !== "string" || !/^\d{4,12}$/.test(staffPin))) ||
    (ownerPin === undefined && staffPin === undefined)
  ) {
    return jsonResponse(400, { error: "Invalid PIN change request." });
  }

  const supabase = serviceClient();
  const pinPepper = Deno.env.get("PIN_PEPPER");
  if (!pinPepper) {
    return jsonResponse(500, { error: "PIN storage is not configured." });
  }
  const { data: wash, error: lookupError } = await supabase
    .from("car_washes")
    .select("id, owner_phone, owner_pin, owner_pin_hash")
    .eq("id", washId)
    .maybeSingle();
  if (lookupError) {
    console.error("Could not load PIN change target.", lookupError.message);
    return jsonResponse(500, { error: "Could not change PIN." });
  }
  if (!wash) {
    return jsonResponse(403, { error: "Current owner PIN is incorrect." });
  }
  const { data: allowed, error: limitError } = await supabase.rpc(
    "is_washgo_pin_login_allowed",
    { p_phone: wash.owner_phone, p_role: "owner" },
  );
  if (limitError) {
    console.error("Could not check PIN change limit.", limitError.message);
    return jsonResponse(500, { error: "Could not change PIN." });
  }
  if (allowed !== true) {
    return jsonResponse(429, { error: "Too many attempts. Try again later." });
  }
  const isCurrentPinValid = wash.owner_pin_hash
    ? await verifyPinHash(currentPin, wash.owner_pin_hash, pinPepper)
    : String(wash.owner_pin ?? "").trim() === currentPin;
  if (!isCurrentPinValid) {
    const { error } = await supabase.rpc("record_washgo_pin_login_failure", {
      p_phone: wash.owner_phone,
      p_role: "owner",
    });
    if (error) {
      console.error("Could not record PIN change failure.", error.message);
      return jsonResponse(500, { error: "Could not change PIN." });
    }
    return jsonResponse(403, { error: "Current owner PIN is incorrect." });
  }
  const { error: clearError } = await supabase.rpc(
    "clear_washgo_pin_login_failures",
    { p_phone: wash.owner_phone, p_role: "owner" },
  );
  if (clearError) {
    console.error("Could not clear PIN change failures.", clearError.message);
    return jsonResponse(500, { error: "Could not change PIN." });
  }

  const updates: Record<string, string | null> = {};
  if (typeof ownerPin === "string") {
    updates.owner_pin_hash = await hashPin(ownerPin, pinPepper);
    updates.owner_pin = null;
  }
  if (typeof staffPin === "string") {
    updates.staff_pin_hash = await hashPin(staffPin, pinPepper);
    updates.staff_pin = null;
  }
  const { error: updateError } = await supabase
    .from("car_washes")
    .update(updates)
    .eq("id", washId);
  if (updateError) {
    console.error("Could not save PIN change.", updateError.message);
    return jsonResponse(500, { error: "Could not change PIN." });
  }
  return jsonResponse(200, { ok: true });
});
