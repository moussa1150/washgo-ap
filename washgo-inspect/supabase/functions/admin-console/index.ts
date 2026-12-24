import {
  corsHeaders,
  hashPin,
  jsonResponse,
  readJson,
  serviceClient,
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

  const authorization = request.headers.get("Authorization");
  const accessToken = authorization?.match(/^Bearer (.+)$/i)?.[1];
  if (!accessToken) {
    return jsonResponse(401, { error: "Authentication required." });
  }

  const supabase = serviceClient();
  const { data: authData, error: authError } = await supabase.auth.getUser(
    accessToken,
  );
  if (authError || !authData.user) {
    return jsonResponse(401, { error: "Authentication required." });
  }

  const { data: admin, error: adminError } = await supabase
    .from("washgo_admins")
    .select("user_id")
    .eq("user_id", authData.user.id)
    .maybeSingle();
  if (adminError) {
    console.error("Could not check admin role.", adminError.message);
    return jsonResponse(500, { error: "Could not authorize admin request." });
  }
  if (!admin) {
    return jsonResponse(403, { error: "Administrator access required." });
  }

  const body = await readJson(request);
  const action = body?.action;
  if (action === "verify") return jsonResponse(200, { ok: true });

  if (action === "list") {
    const [washes, orders, users, complaints] = await Promise.all([
      supabase
        .from("car_washes")
        .select(
          "id, name, address, owner_phone, rating, rating_count, is_approved, subscription_status, subscription_end_date, lat, lng",
        )
        .order("created_at", { ascending: false }),
      supabase.from("orders").select("car_wash_id, status, total_price"),
      supabase.from("users").select("id"),
      supabase
        .from("complaints")
        .select(
          "id, car_wash_id, complaint_type, description, created_at",
        )
        .order("created_at", { ascending: false }),
    ]);
    const queryError = washes.error ?? orders.error ?? users.error ??
      complaints.error;
    if (queryError) {
      console.error("Could not load admin overview.", queryError.message);
      return jsonResponse(500, { error: "Could not load admin data." });
    }
    return jsonResponse(200, {
      washes: washes.data ?? [],
      orders: orders.data ?? [],
      users_cnt: users.data?.length ?? 0,
      complaints: complaints.data ?? [],
    });
  }

  const washId = body?.washId;
  if (typeof washId !== "string" || !uuidPattern.test(washId)) {
    return jsonResponse(400, { error: "Invalid car wash identifier." });
  }

  let result;
  if (action === "extend") {
    const days = body?.days;
    if (days !== 30 && days !== 365) {
      return jsonResponse(400, { error: "Invalid subscription duration." });
    }
    result = await supabase.from("car_washes").update({
      is_approved: true,
      subscription_status: "active",
      subscription_end_date: new Date(
        Date.now() + days * 24 * 60 * 60 * 1000,
      ).toISOString(),
    }).eq("id", washId);
  } else if (action === "set-active") {
    if (typeof body?.active !== "boolean") {
      return jsonResponse(400, { error: "Invalid activation state." });
    }
    result = await supabase.from("car_washes").update({
      is_approved: body.active,
      subscription_status: body.active ? "active" : "suspended",
    }).eq("id", washId);
  } else if (action === "set-owner-pin") {
    if (typeof body?.pin !== "string" || !/^\d{4,12}$/.test(body.pin)) {
      return jsonResponse(400, { error: "PIN must contain 4 to 12 digits." });
    }
    const pinPepper = Deno.env.get("PIN_PEPPER");
    if (!pinPepper) {
      return jsonResponse(500, { error: "PIN storage is not configured." });
    }
    result = await supabase.from("car_washes").update({
      owner_pin_hash: await hashPin(body.pin, pinPepper),
      owner_pin: null,
    }).eq("id", washId);
  } else if (action === "delete") {
    result = await supabase.from("car_washes").delete().eq("id", washId);
  } else {
    return jsonResponse(400, { error: "Unknown admin action." });
  }

  if (result.error) {
    console.error("Admin action failed.", result.error.message);
    return jsonResponse(500, { error: "Admin action failed." });
  }
  return jsonResponse(200, { ok: true });
});
