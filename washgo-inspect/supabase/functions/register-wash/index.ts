import {
  corsHeaders,
  hashPin,
  isE164Phone,
  jsonResponse,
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

  const body = await readJson(request);
  const name = typeof body?.name === "string" ? body.name.trim() : "";
  const address = typeof body?.address === "string" ? body.address.trim() : "";
  const phone = body?.phone;
  const pin = body?.pin;
  const latitude = body?.latitude;
  const longitude = body?.longitude;
  if (
    name.length === 0 ||
    name.length > 120 ||
    address.length > 300 ||
    !isE164Phone(phone) ||
    typeof pin !== "string" ||
    !/^\d{4,12}$/.test(pin) ||
    typeof latitude !== "number" ||
    !Number.isFinite(latitude) ||
    latitude < -90 ||
    latitude > 90 ||
    typeof longitude !== "number" ||
    !Number.isFinite(longitude) ||
    longitude < -180 ||
    longitude > 180
  ) {
    return jsonResponse(400, { error: "Invalid car wash registration." });
  }

  const pinPepper = Deno.env.get("PIN_PEPPER");
  if (!pinPepper) {
    return jsonResponse(500, { error: "PIN storage is not configured." });
  }
  const supabase = serviceClient();
  const { error } = await supabase.from("car_washes").insert({
    name,
    address,
    owner_phone: phone,
    owner_pin_hash: await hashPin(pin, pinPepper),
    owner_pin: null,
    lat: latitude,
    lng: longitude,
    is_approved: false,
    subscription_status: "pending",
  });
  if (error) {
    console.error("Could not create car wash application.", error.message);
    return jsonResponse(500, {
      error: "Could not submit car wash application.",
    });
  }
  return jsonResponse(200, { submitted: true });
});
