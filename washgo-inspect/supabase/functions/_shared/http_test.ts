import { hashPin, isE164Phone, verifyPinHash } from "./http.ts";

Deno.test("PIN hashes verify only the original PIN", async () => {
  const hash = await hashPin("4821", "test-only-pepper");

  if (!await verifyPinHash("4821", hash, "test-only-pepper")) {
    throw new Error("The generated PIN hash did not verify.");
  }
  if (await verifyPinHash("4822", hash, "test-only-pepper")) {
    throw new Error("A different PIN verified against the hash.");
  }
});

Deno.test("E.164 validation rejects malformed phone numbers", () => {
  if (!isE164Phone("+905321234567")) {
    throw new Error("A valid E.164 phone number was rejected.");
  }
  if (isE164Phone("0532 123 4567") || isE164Phone("+123")) {
    throw new Error("An invalid E.164 phone number was accepted.");
  }
});
