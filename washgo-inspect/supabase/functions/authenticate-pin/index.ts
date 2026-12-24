import { createClient } from "https://esm.sh/@supabase/supabase-js@2.121.0";
import {
  corsHeaders,
  hashPin,
  isE164Phone,
  jsonResponse,
  readJson,
  sha256,
  serviceClient,
  verifyPinHash,
} from "../_shared/http.ts";

async function createPinSession(
  supabase: ReturnType<typeof serviceClient>,
  identity: {
    role: "customer" | "owner" | "staff";
    phone: string;
    customerId?: string;
    washId?: string;
    permissions?: Record<string, unknown>;
  },
) {
  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !anonKey) throw new Error("Supabase client configuration is missing.");

  const identityKey = [identity.role, identity.phone, identity.washId ?? ""]
    .join(":");
  const email = `${await sha256(identityKey)}@identity.washgo.invalid`;
  const password = Array.from(crypto.getRandomValues(new Uint8Array(32)))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
  const { data: existing, error: lookupError } = await supabase
    .from("washgo_auth_identities")
    .select("auth_user_id")
    .eq("identity_key", identityKey)
    .maybeSingle();
  if (lookupError) throw lookupError;

  let authUserId = existing?.auth_user_id as string | undefined;
  if (authUserId) {
    const { error } = await supabase.auth.admin.updateUserById(authUserId, {
      email,
      email_confirm: true,
      password,
    });
    if (error) throw error;
  } else {
    const { data, error } = await supabase.auth.admin.createUser({
      email,
      email_confirm: true,
      password,
    });
    if (error || !data.user) throw error ?? new Error("Could not create PIN identity.");
    authUserId = data.user.id;

    const { error: insertError } = await supabase
      .from("washgo_auth_identities")
      .insert({
        auth_user_id: authUserId,
        identity_key: identityKey,
        role: identity.role,
        phone: identity.phone,
        customer_id: identity.customerId ?? null,
        car_wash_id: identity.washId ?? null,
        permissions: identity.permissions ?? {},
      });
    if (insertError) {
      await supabase.auth.admin.deleteUser(authUserId);
      throw insertError;
    }
  }

  const client = createClient(url, anonKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data, error } = await client.auth.signInWithPassword({ email, password });
  if (error || !data.session) throw error ?? new Error("Could not issue PIN session.");
  return data.session;
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse(405, { error: "Method not allowed." });
  }

  const body = await readJson(request);
  const role = body?.role;
  const phone = body?.phone;
  const pin = body?.pin;
  if (
    (role !== "customer" && role !== "owner") ||
    !isE164Phone(phone) ||
    typeof pin !== "string" ||
    !/^\d{4,12}$/.test(pin)
  ) {
    return jsonResponse(200, { ok: false });
  }

  const pinPepper = Deno.env.get("PIN_PEPPER");
  if (!pinPepper) {
    return jsonResponse(500, {
      error: "PIN authentication is not configured.",
    });
  }
  const supabase = serviceClient();
  const { data: loginAllowed, error: limitError } = await supabase.rpc(
    "is_washgo_pin_login_allowed",
    { p_phone: phone, p_role: role },
  );
  if (limitError) {
    console.error("Could not check PIN login limit.", limitError.message);
    return jsonResponse(500, { error: "Could not authenticate." });
  }
  if (loginAllowed !== true) return jsonResponse(200, { ok: false });

  const recordFailure = async () => {
    const { error } = await supabase.rpc("record_washgo_pin_login_failure", {
      p_phone: phone,
      p_role: role,
    });
    if (error) {
      console.error("Could not record PIN login failure.", error.message);
      return false;
    }
    return true;
  };
  const clearFailures = async () => {
    const { error } = await supabase.rpc("clear_washgo_pin_login_failures", {
      p_phone: phone,
      p_role: role,
    });
    if (error) {
      console.error("Could not clear PIN login failures.", error.message);
      return false;
    }
    return true;
  };

  if (role === "customer") {
    const { data: user, error } = await supabase
      .from("users")
      .select("id, phone, full_name, password_pin, password_pin_hash")
      .eq("phone", phone)
      .maybeSingle();
    if (error) {
      console.error("Could not authenticate customer.", error.message);
      return jsonResponse(500, { error: "Could not authenticate." });
    }
    const valid = user === null
      ? false
      : user.password_pin_hash
      ? await verifyPinHash(pin, user.password_pin_hash, pinPepper)
      : String(user.password_pin ?? "").trim() === pin;
    if (!user || !valid) {
      if (!await recordFailure()) {
        return jsonResponse(500, { error: "Could not authenticate." });
      }
      return jsonResponse(200, { ok: false });
    }
    if (!await clearFailures()) {
      return jsonResponse(500, { error: "Could not authenticate." });
    }
    if (!user.password_pin_hash) {
      const { error: upgradeError } = await supabase
        .from("users")
        .update({
          password_pin_hash: await hashPin(pin, pinPepper),
          password_pin: null,
        })
        .eq("id", user.id);
      if (upgradeError) {
        console.error(
          "Could not upgrade customer PIN storage.",
          upgradeError.message,
        );
        return jsonResponse(500, { error: "Could not authenticate." });
      }
    }
    const safeUser = {
      id: user.id,
      phone: user.phone,
      full_name: user.full_name,
    };
    try {
      const session = await createPinSession(supabase, {
        role: "customer",
        phone,
        customerId: user.id,
      });
      return jsonResponse(200, { ok: true, user: safeUser, session });
    } catch (sessionError) {
      console.error(
        "Could not issue customer PIN session.",
        sessionError instanceof Error ? sessionError.message : "Unknown error.",
      );
      return jsonResponse(500, { error: "Could not authenticate." });
    }
  }

  const { data: washes, error } = await supabase
    .from("car_washes")
    .select(
      "id, owner_phone, owner_pin, staff_pin, owner_pin_hash, staff_pin_hash, staff_perms, is_approved, subscription_status",
    )
    .or(`owner_phone.eq.${phone},owner_phone.eq.${phone.replace("+", "")}`)
    .limit(2);
  if (error) {
    console.error("Could not authenticate wash account.", error.message);
    return jsonResponse(500, { error: "Could not authenticate." });
  }
  if (!washes || washes.length !== 1) {
    if (!await recordFailure()) {
      return jsonResponse(500, { error: "Could not authenticate." });
    }
    return jsonResponse(200, { ok: false });
  }
  const wash = washes[0];

  const isOwner = wash.owner_pin_hash
    ? await verifyPinHash(pin, wash.owner_pin_hash, pinPepper)
    : String(wash.owner_pin ?? "").trim() === pin;
  const isStaff = !isOwner &&
    (wash.staff_pin_hash
      ? await verifyPinHash(pin, wash.staff_pin_hash, pinPepper)
      : String(wash.staff_pin ?? "").trim() === pin);
  if (!isOwner && !isStaff) {
    if (!await recordFailure()) {
      return jsonResponse(500, { error: "Could not authenticate." });
    }
    return jsonResponse(200, { ok: false });
  }
  if (!await clearFailures()) {
    return jsonResponse(500, { error: "Could not authenticate." });
  }
  const needsOwnerUpgrade = isOwner && !wash.owner_pin_hash;
  const needsStaffUpgrade = isStaff && !wash.staff_pin_hash;
  if (needsOwnerUpgrade || needsStaffUpgrade) {
    const updates: Record<string, string | null> = {};
    if (needsOwnerUpgrade) {
      updates.owner_pin_hash = await hashPin(pin, pinPepper);
      updates.owner_pin = null;
    }
    if (needsStaffUpgrade) {
      updates.staff_pin_hash = await hashPin(pin, pinPepper);
      updates.staff_pin = null;
    }
    const { error: upgradeError } = await supabase
      .from("car_washes")
      .update(updates)
      .eq("id", wash.id);
    if (upgradeError) {
      console.error(
        "Could not upgrade wash PIN storage.",
        upgradeError.message,
      );
      return jsonResponse(500, { error: "Could not authenticate." });
    }
  }
  if (wash.is_approved !== true || wash.subscription_status !== "active") {
    return jsonResponse(200, { ok: false, reason: "inactive" });
  }

  let session;
  try {
    const staffPerms = wash.staff_perms && typeof wash.staff_perms === "object"
      ? wash.staff_perms as Record<string, unknown>
      : {};
    session = await createPinSession(supabase, {
      role: isStaff ? "staff" : "owner",
      phone,
      washId: wash.id,
      permissions: isStaff ? staffPerms : {},
    });
  } catch (sessionError) {
    console.error(
      "Could not issue wash PIN session.",
      sessionError instanceof Error ? sessionError.message : "Unknown error.",
    );
    return jsonResponse(500, { error: "Could not authenticate." });
  }

  return jsonResponse(200, {
    ok: true,
    washId: wash.id,
    isStaff,
    session,
  });
});
