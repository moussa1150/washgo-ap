import {
  corsHeaders,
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
  if (!isE164Phone(phone) || !["customer", "owner"].includes(String(role))) {
    return jsonResponse(400, { error: "Invalid reset request." });
  }

  const botToken = Deno.env.get("TELEGRAM_BOT_TOKEN");
  const adminChatId = Deno.env.get("WASHGO_ADMIN_CHAT_ID");
  const pepper = Deno.env.get("PIN_RESET_PEPPER");
  if (!botToken || !adminChatId || !pepper) {
    return jsonResponse(500, { error: "PIN reset service is not configured." });
  }

  const supabase = serviceClient();
  let accountExists = false;
  if (role === "customer") {
    const { data, error } = await supabase
      .from("users")
      .select("id")
      .eq("phone", phone)
      .maybeSingle();
    if (error) {
      console.error("Could not check customer reset target.", error.message);
      return jsonResponse(500, { error: "Could not process reset request." });
    }
    accountExists = data !== null;
  } else {
    const { data, error } = await supabase
      .from("car_washes")
      .select("id")
      .eq("owner_phone", phone)
      .limit(1)
      .maybeSingle();
    if (error) {
      console.error("Could not check owner reset target.", error.message);
      return jsonResponse(500, { error: "Could not process reset request." });
    }
    accountExists = data !== null;
  }

  if (accountExists) {
    const upperBound = Math.floor(0x1_0000_0000 / 1_000_000) * 1_000_000;
    let randomValue: number;
    do {
      randomValue = crypto.getRandomValues(new Uint32Array(1))[0];
    } while (randomValue >= upperBound);
    const otp = (randomValue % 1_000_000).toString().padStart(6, "0");
    const otpHash = await sha256(`${pepper}:${phone}:${role}:${otp}`);
    const expiresAt = new Date(Date.now() + 10 * 60 * 1000).toISOString();
    const { data: reserved, error: reserveError } = await supabase.rpc(
      "reserve_washgo_pin_reset",
      {
        p_phone: phone,
        p_role: role,
        p_otp_hash: otpHash,
        p_expires_at: expiresAt,
      },
    );
    if (reserveError) {
      console.error("Could not reserve PIN reset.", reserveError.message);
      return jsonResponse(500, { error: "Could not process reset request." });
    }
    if (reserved !== true) {
      return jsonResponse(429, {
        error: "Too many reset requests. Try again later.",
      });
    }

    const telegramResponse = await fetch(
      `https://api.telegram.org/bot${botToken}/sendMessage`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          chat_id: adminChatId,
          text:
            `WashGo PIN reset request\nRole: ${role}\nPhone: ${phone}\nCode: ${otp}\nExpires in 10 minutes.`,
        }),
      },
    );
    if (!telegramResponse.ok) {
      console.error("Telegram rejected the PIN reset notification.");
      return jsonResponse(502, { error: "Could not deliver reset request." });
    }
  }

  return jsonResponse(200, {
    message: "If the account exists, the reset request was sent to support.",
  });
});
