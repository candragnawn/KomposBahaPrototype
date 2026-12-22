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
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    if (!supabaseUrl || !serviceRoleKey || !anonKey) {
      return json(500, { ok: false, error: "Konfigurasi server belum lengkap." });
    }

    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return json(401, { ok: false, error: "Sesi tidak valid. Silakan masuk kembali." });
    }

    const callerClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
      auth: { autoRefreshToken: false, persistSession: false },
    });
    const { data: userRes, error: authErr } = await callerClient.auth.getUser();
    if (authErr || !userRes?.user) {
      return json(401, { ok: false, error: "Sesi berakhir. Silakan masuk kembali." });
    }
    const callerId = userRes.user.id;

    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { autoRefreshToken: false, persistSession: false },
    });

    const body = await req.json();
    const action = String(body?.action ?? "");

    // ── Action: delete_self_auth (wajib sudah memanggil RPC delete_own_account) ──
    if (action === "delete_self_auth") {
      const { data: profile, error: profErr } = await admin
        .from("users")
        .select("id, deleted_at")
        .eq("id", callerId)
        .maybeSingle();

      if (profErr || !profile || !profile.deleted_at) {
        return json(403, {
          ok: false,
          error: "Panggil RPC delete_own_account terlebih dahulu sebelum menghapus kredensial.",
        });
      }

      // Ban permanen akun Auth + acak password agar tidak bisa login kembali
      // sembari menjaga foreign key histori transaksi TPS 3R tetap utuh.
      const randomSecret = crypto.randomUUID() + "-" + crypto.randomUUID();
      const { error: banErr } = await admin.auth.admin.updateUserById(callerId, {
        email: `deleted-${callerId}@deleted.gobaha.id`,
        password: randomSecret,
        ban_duration: "876000h",
      });

      if (banErr) {
        return json(500, { ok: false, error: banErr.message });
      }
      return json(200, { ok: true });
    }

    // ── Aksi khusus Admin Desa ──
    const { data: callerProfile, error: roleErr } = await admin
      .from("users")
      .select("id, role, is_active, deleted_at")
      .eq("id", callerId)
      .maybeSingle();

    if (
      roleErr ||
      !callerProfile ||
      callerProfile.role !== "admin" ||
      !callerProfile.is_active ||
      callerProfile.deleted_at
    ) {
      return json(403, { ok: false, error: "Hanya Admin Desa yang dapat menjalankan aksi ini." });
    }

    if (action === "create_user") {
      const name = String(body?.name ?? "").trim();
      const phone = normalizePhone(String(body?.phone ?? ""));
      const pin = String(body?.pin ?? "");
      const role = String(body?.role ?? "warga");
      const banjar = String(body?.banjar ?? "").trim();
      const address = String(body?.address ?? "").trim();
      const vehicle = String(body?.vehicle ?? "").trim();

      if (name.length < 3) return json(400, { ok: false, error: "Nama minimal 3 huruf." });
      if (!/^08[0-9]{8,12}$/.test(phone)) {
        return json(400, { ok: false, error: "Nomor HP harus diawali 08 (10–14 angka)." });
      }
      if (!/^[0-9]{6}$/.test(pin)) {
        return json(400, { ok: false, error: "PIN harus terdiri dari 6 angka." });
      }
      if (!["warga", "driver", "tps", "admin"].includes(role)) {
        return json(400, { ok: false, error: "Peran pengguna tidak valid." });
      }

      const { data: dup } = await admin
        .from("users")
        .select("id")
        .eq("phone", phone)
        .is("deleted_at", null)
        .maybeSingle();
      if (dup) {
        return json(409, { ok: false, error: "Nomor HP sudah dipakai akun lain." });
      }

      const email = `${phone}@gobaha.id`;
      const { data: created, error: createErr } = await admin.auth.admin.createUser({
        email,
        password: pin,
        email_confirm: true,
        user_metadata: { name, phone, banjar, address },
      });
      if (createErr || !created?.user) {
        return json(400, { ok: false, error: createErr?.message ?? "Gagal membuat pengguna." });
      }

      const newId = created.user.id;
      const { error: updErr } = await admin
        .from("users")
        .update({ name, phone, role, banjar, address, vehicle, is_active: true })
        .eq("id", newId);
      if (updErr) {
        return json(500, { ok: false, error: updErr.message });
      }

      return json(200, { ok: true, user_id: newId });
    }

    if (action === "update_user_phone") {
      const targetId = String(body?.target_id ?? "").trim();
      const phone = normalizePhone(String(body?.phone ?? ""));
      if (!targetId) return json(400, { ok: false, error: "ID pengguna wajib diisi." });
      if (!/^08[0-9]{8,12}$/.test(phone)) {
        return json(400, { ok: false, error: "Nomor HP harus diawali 08 (10-14 angka)." });
      }

      const { data: target } = await admin
        .from("users")
        .select("id, deleted_at")
        .eq("id", targetId)
        .maybeSingle();
      if (!target || target.deleted_at) {
        return json(404, { ok: false, error: "Pengguna tidak ditemukan." });
      }

      const { data: dup } = await admin
        .from("users")
        .select("id")
        .eq("phone", phone)
        .is("deleted_at", null)
        .neq("id", targetId)
        .maybeSingle();
      if (dup) {
        return json(409, { ok: false, error: "Nomor HP sudah dipakai akun lain." });
      }

      const newEmail = `${phone}@gobaha.id`;
      const { error: authUpdErr } = await admin.auth.admin.updateUserById(targetId, {
        email: newEmail,
        email_confirm: true,
      });
      if (authUpdErr) {
        return json(500, { ok: false, error: authUpdErr.message });
      }

      const { error: profUpdErr } = await admin
        .from("users")
        .update({ phone })
        .eq("id", targetId);
      if (profUpdErr) {
        return json(500, { ok: false, error: profUpdErr.message });
      }

      return json(200, { ok: true, email: newEmail });
    }

    if (action === "reset_pin") {
      const targetId = String(body?.target_id ?? "").trim();
      const newPin = String(body?.new_pin ?? "");
      if (!targetId) return json(400, { ok: false, error: "ID pengguna wajib diisi." });
      if (!/^[0-9]{6}$/.test(newPin)) {
        return json(400, { ok: false, error: "PIN baru harus terdiri dari 6 angka." });
      }

      const { data: target } = await admin
        .from("users")
        .select("id, deleted_at")
        .eq("id", targetId)
        .maybeSingle();
      if (!target || target.deleted_at) {
        return json(404, { ok: false, error: "Pengguna tidak ditemukan." });
      }

      const { error: updErr } = await admin.auth.admin.updateUserById(targetId, {
        password: newPin,
      });
      if (updErr) {
        return json(500, { ok: false, error: updErr.message });
      }

      await admin.from("notifications").insert({
        user_id: targetId,
        title: "PIN diatur ulang",
        body: "PIN akun Anda telah diatur ulang oleh Admin Desa. Segera ganti PIN di menu Profil.",
        type: "info",
      });

      return json(200, { ok: true });
    }

    return json(400, { ok: false, error: "Aksi tidak dikenal." });
  } catch (_err) {
    return json(400, { ok: false, error: "Format permintaan tidak valid." });
  }
});
