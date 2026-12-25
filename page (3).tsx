'use client';
import { useEffect, useState } from 'react';
import { useParams } from 'next/navigation';
import { rs } from '../../../lib/db';
export default function Menu() {
  const { token } = useParams();
  const [d, setD] = useState<any>(null), [cart, setCart] = useState<Record<string, number>>({}), [note, setNote] = useState(''), [msg, setMsg] = useState(''), [busy, setBusy] = useState(false);
  useEffect(() => { fetch('/api/order?token=' + token).then(r => r.json()).then(setD).catch(() => setD({ error: 'Network error' })); }, [token]);
  if (!d) return <p>Loading…</p>;
  if (d.error) return <p>{d.error}</p>;
  const add = (id: string, n: number) => setCart({ ...cart, [id]: Math.min(50, Math.max(0, (cart[id] || 0) + n)) });
  const items = Object.entries(cart).filter(([, q]) => q > 0).map(([product_id, qty]) => ({ product_id, qty }));
  const sub = d.products.reduce((s, p) => s + p.price_paise * (cart[p.id] || 0), 0);
  async function order() {
    setBusy(true);
    const res = await fetch('/api/order', { method: 'POST', body: JSON.stringify({ token, items, note }) }).then(r => r.json()).catch(() => ({ error: 'Network error. Ask staff before ordering again.' }));
    setBusy(false); setMsg(res.error || 'Order placed!'); if (res.ok) setCart({});
  }
  return <><h1>{d.restaurant.name}</h1><p>Table {d.table}</p>
    {d.products.map(p => <section key={p.id}>{p.is_veg ? '🟢' : '🔴'} {p.name} · {rs(p.price_paise)}<div><button onClick={() => add(p.id, -1)}>−</button> {cart[p.id] || 0} <button onClick={() => add(p.id, 1)}>+</button></div></section>)}
    <input placeholder="Cooking instructions" value={note} onChange={e => setNote(e.target.value)} />
    <p>Total: {rs(sub + Math.round(sub * d.restaurant.tax_bps / 10000))}</p>
    <button disabled={busy || !items.length} onClick={order}>Place order</button><p>{msg}</p></>;
}
