import {
  corsHeaders,
  hashPin,
  isE164Phone,
  jsonResponse,
  readJson,
  serviceClient,
  sha256,
} from "../_shared/http.ts";

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse(405, { error: "Method not allowed." });
  }

  const body = await readJson(request);
  const phone = body?.phone;
  const role = body?.role;
  const otp = body?.otp;
  const newPin = body?.newPin;
  if (
    !isE164Phone(phone) ||
    !["customer", "owner"].includes(String(role)) ||
    typeof otp !== "string" ||
    !/^\d{6}$/.test(otp) ||
    typeof newPin !== "string" ||
    !/^\d{4,12}$/.test(newPin)
  ) {
    return jsonResponse(400, { error: "Invalid reset request." });
  }

  const pepper = Deno.env.get("PIN_RESET_PEPPER");
  const pinPepper = Deno.env.get("PIN_PEPPER");
  if (!pepper || !pinPepper) {
    return jsonResponse(500, { error: "PIN reset service is not configured." });
  }
  const expectedHash = await sha256(`${pepper}:${phone}:${role}:${otp}`);
  const newPinHash = await hashPin(newPin, pinPepper);
  const supabase = serviceClient();
  const { data: verified, error } = await supabase.rpc(
    "complete_washgo_pin_reset",
    {
      p_phone: phone,
      p_role: role,
      p_otp_hash: expectedHash,
      p_new_pin_hash: newPinHash,
    },
  );
  if (error) {
    console.error("Could not complete PIN reset.", error.message);
    return jsonResponse(500, { error: "Could not update PIN." });
  }
  return verified === true
    ? jsonResponse(200, { verified: true })
    : jsonResponse(400, { error: "Invalid or expired reset code." });
});
