import { createClient } from 'npm:@supabase/supabase-js@2';

// Deletes the signed-in caller. Ledger rows are removed by ON DELETE CASCADE.
Deno.serve(async (req) => {
  const token = (req.headers.get('Authorization') ?? '').replace('Bearer ', '');
  const admin = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  );
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data.user) return new Response('unauthorized', { status: 401 });
  for (;;) { // remove the user's receipt files first
    const { data: files } = await admin.storage.from('receipts')
      .list(data.user.id, { limit: 100 });
    if (!files?.length) break;
    const { error: removeError } = await admin.storage.from('receipts')
      .remove(files.map((f) => `${data.user.id}/${f.name}`));
    if (removeError) return new Response('failed', { status: 500 });
  }
  await admin.storage.from('avatars').remove([`${data.user.id}/avatar.jpg`]);
  const { error: failed } = await admin.auth.admin.deleteUser(data.user.id);
  return new Response(failed ? 'failed' : 'ok', { status: failed ? 500 : 200 });
});
