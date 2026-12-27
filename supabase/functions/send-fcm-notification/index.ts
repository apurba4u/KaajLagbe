// Supabase Edge Function: send-fcm-notification
// Triggered by a Supabase Database Webhook on `public.notifications` INSERT.
// Secrets required (set in Supabase Edge Function Secrets, NEVER in Flutter app):
//   - SUPABASE_URL
//   - SUPABASE_SERVICE_ROLE_KEY
//   - FCM_SERVER_KEY or FCM_PROJECT_ID + FCM_ACCESS_TOKEN (optional)

import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

interface NotificationRecord {
  id: string;
  user_id: string;
  title: string;
  body: string;
  type?: string;
}

serve(async (req: Request) => {
  try {
    const payload = await req.json();
    const record: NotificationRecord | undefined = payload?.record;

    if (!record || !record.user_id) {
      return new Response(JSON.stringify({ ok: false, error: "Invalid webhook payload" }), {
        status: 400,
        headers: { "Content-Type": "application/json" },
      });
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const fcmProjectId = Deno.env.get("FCM_PROJECT_ID");
    const fcmAccessToken = Deno.env.get("FCM_ACCESS_TOKEN");

    if (!supabaseUrl || !serviceRoleKey) {
      return new Response(JSON.stringify({ ok: false, skipped: "Missing Supabase env" }), {
        status: 200,
        headers: { "Content-Type": "application/json" },
      });
    }

    const supabase = createClient(supabaseUrl, serviceRoleKey);
    const { data: tokens, error } = await supabase
      .from("device_tokens")
      .select("token, platform")
      .eq("user_id", record.user_id);

    if (error || !tokens || tokens.length === 0) {
      return new Response(JSON.stringify({ ok: true, sent: 0, reason: "No device tokens" }), {
        status: 200,
        headers: { "Content-Type": "application/json" },
      });
    }

    if (!fcmProjectId || !fcmAccessToken) {
      return new Response(
        JSON.stringify({
          ok: true,
          sent: 0,
          skipped: "FCM credentials not configured in Edge Function secrets",
        }),
        { status: 200, headers: { "Content-Type": "application/json" } },
      );
    }

    let sent = 0;
    for (const row of tokens) {
      const res = await fetch(
        `https://fcm.googleapis.com/v1/projects/${fcmProjectId}/messages:send`,
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${fcmAccessToken}`,
          },
          body: JSON.stringify({
            message: {
              token: row.token,
              notification: {
                title: record.title,
                body: record.body,
              },
              data: {
                notification_id: record.id,
                type: record.type ?? "general",
              },
            },
          }),
        },
      );
      if (res.ok) sent++;
    }

    return new Response(JSON.stringify({ ok: true, sent }), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  } catch (err) {
    return new Response(JSON.stringify({ ok: false, error: String(err) }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  }
});
