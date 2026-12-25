import { createClient } from '@supabase/supabase-js';
const admin = () => createClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.SUPABASE_SERVICE_ROLE_KEY!);
const fail = (error: string) => Response.json({ error }, { status: 400 });
export async function GET(req: Request) {
  const token = new URL(req.url).searchParams.get('token');
  const a = admin();
  const { data: t } = await a.from('dining_tables').select('name, restaurant_id').eq('qr_token', token).eq('active', true).maybeSingle();
  if (!t) return fail('Invalid QR code');
  const { data: live } = await a.rpc('is_live', { rid: t.restaurant_id });
  if (!live) return fail('Ordering is unavailable');
  const [r, p] = await Promise.all([
    a.from('restaurants').select('name, tax_bps').eq('id', t.restaurant_id).single(),
    a.from('products').select('id, name, price_paise, is_veg').eq('restaurant_id', t.restaurant_id).eq('available', true)]);
  return Response.json({ table: t.name, restaurant: r.data, products: p.data });
}
export async function POST(req: Request) {
  const b = await req.json().catch(() => null);
  if (!b?.token || !Array.isArray(b.items)) return fail('Invalid order');
  const { error } = await admin().rpc('place_qr_order', { p_token: b.token, p_items: b.items, p_note: String(b.note || '').slice(0, 500) });
  return error ? fail('Could not place the order') : Response.json({ ok: true });
}
