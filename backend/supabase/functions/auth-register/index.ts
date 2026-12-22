import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(status: number, payload: Record<string, unknown>) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function normalizePhone(raw: string): string {
  let d = raw.replace(/[^0-9]/g, "");
  if (d.startsWith("62")) d = "0" + d.slice(2);
  if (d.startsWith("8")) d = "0" + d;
  return d;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json(405, { ok: false, error: "Method not allowed" });
  }

  try {
    const body = await req.json();
    const name = String(body?.name ?? "").trim();
    const phone = normalizePhone(String(body?.phone ?? ""));
    const pin = String(body?.pin ?? "");
    const banjar = String(body?.banjar ?? "").trim();
    const address = String(body?.address ?? "").trim();

    if (name.length < 3) {
      return json(400, { ok: false, error: "Nama minimal 3 huruf." });
    }
    if (!/^08[0-9]{8,12}$/.test(phone)) {
      return json(400, { ok: false, error: "Nomor HP harus diawali 08 dan terdiri dari 10–14 angka." });
    }
    if (!/^[0-9]{6}$/.test(pin)) {
      return json(400, { ok: false, error: "PIN harus terdiri dari 6 angka." });
    }
    if (!banjar) {
      return json(400, { ok: false, error: "Banjar wajib dipilih." });
    }
    if (!address) {
      return json(400, { ok: false, error: "Alamat rumah wajib diisi." });
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !serviceRoleKey) {
      return json(500, { ok: false, error: "Konfigurasi server belum lengkap." });
    }

    const supabaseAdmin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { autoRefreshToken: false, persistSession: false },
    });

    const { data: existing, error: lookupErr } = await supabaseAdmin
      .from("users")
      .select("id")
      .eq("phone", phone)
      .is("deleted_at", null)
      .maybeSingle();

    if (lookupErr) {
      return json(500, { ok: false, error: "Gagal memeriksa nomor HP." });
    }
    if (existing) {
      return json(409, { ok: false, error: "Nomor HP ini sudah terdaftar. Silakan masuk." });
    }

    const email = `${phone}@gobaha.id`;
    const { data, error } = await supabaseAdmin.auth.admin.createUser({
      email,
      password: pin,
      email_confirm: true,
      user_metadata: { name, phone, banjar, address },
    });

    if (error || !data?.user) {
      const msg = error?.message ?? "Gagal mendaftarkan akun.";
      const isDuplicate = msg.toLowerCase().includes("already");
      return json(isDuplicate ? 409 : 400, {
        ok: false,
        error: isDuplicate ? "Nomor HP ini sudah terdaftar. Silakan masuk." : msg,
      });
    }

    return json(200, {
      ok: true,
      user_id: data.user.id,
      email,
    });
  } catch (_err) {
    return json(400, { ok: false, error: "Format permintaan tidak valid." });
  }
});
