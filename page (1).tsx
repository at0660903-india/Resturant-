'use client';
import { useEffect, useState } from 'react';
import { db } from '../../lib/db';
const next = { new: 'accepted', accepted: 'preparing', preparing: 'ready', ready: 'served', served: 'completed' };
export default function Kitchen() {
  const [orders, setOrders] = useState<any[]>([]), [msg, setMsg] = useState('');
  async function load() {
    const { data: { session } } = await db.auth.getSession();
    if (!session) return location.replace('/');
    const { data, error } = await db.from('orders').select('*, order_items(*), dining_tables(name)').in('status', Object.keys(next)).order('created_at');
    if (error) setMsg(error.message); else setOrders(data);
  }
  useEffect(() => {
    load();
    const ch = db.channel('k').on('postgres_changes', { event: '*', schema: 'public', table: 'orders' }, load).subscribe();
    const timer = setInterval(load, 15000);
    return () => { clearInterval(timer); db.removeChannel(ch); };
  }, []);
  async function move(id: string, status: string, reason?: string) {
    const { error } = await db.rpc('set_order_status', { p_order: id, p_status: status, p_reason: reason });
    setMsg(error?.message || ''); load();
  }
  return <><h1>Kitchen</h1><p>{msg}</p>{orders.length === 0 && <p>No open orders.</p>}
    {orders.map(o => <section key={o.id}><b>#{o.order_no} · Table {o.dining_tables?.name} · {o.status}</b> · {new Date(o.created_at).toLocaleTimeString()}
      {o.order_items.map(i => <p key={i.id}>{i.qty} × {i.name}</p>)}{o.note && <p>Note: {o.note}</p>}
      <button onClick={() => move(o.id, next[o.status])}>Mark {next[o.status]}</button>
      {o.status === 'new' && <button onClick={() => move(o.id, 'cancelled', 'Rejected by kitchen')}>Reject</button>}</section>)}</>;
}
