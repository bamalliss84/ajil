-- =====================================================================
-- 15: كشف الحساب العام بأسلوب «رصيد مُرحَّل» (Balance Forward) لفترة
--   * app.public_statement(token, from, to): from شامل و to غير شامل (توقيت جهاز الزبون يُرسل timestamptz)
--     بدون فترة = كل الحركات (نفس سلوك migration 14 للنداء القديم بمعامل واحد)
--   * لكل عملة: الرصيد الحالي من الخادم + رصيد سابق (قبل from) + ديون/سداد الفترة + الرصيد النهائي للفترة
--   * الحركات داخل الفترة فقط، الأحدث أولاً، مع الرصيد بعد كل حركة (حتى 200 حركة + العدد الكلي)
--   * الحركات الملغاة وقيودها لا تظهر ولا تُحسب: الزوج مجموعه صفر فلا يتغير أي رصيد
-- =====================================================================

drop function if exists app.public_statement(text);

create function app.public_statement(p_token text, p_from timestamptz default null, p_to timestamptz default null)
returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  l  app.statement_links;
  c  app.customers;
  st app.stores;
  br app.branches;
  r  jsonb;
begin
  if p_token is null or p_token !~ '^[A-Za-z0-9_-]{22}$' then
    return null;
  end if;
  if p_from is not null and p_to is not null and p_to <= p_from then
    raise exception 'period_invalid: نهاية الفترة قبل بدايتها';
  end if;
  select * into l from app.statement_links where token = p_token and revoked_at is null;
  if l.customer_id is null then return null; end if;
  select * into c  from app.customers where id = l.customer_id;
  select * into st from app.stores where id = l.store_id;
  if c.status = 'archived' or st.status <> 'active' then return null; end if;
  select * into br from app.branches where id = l.branch_id;

  update app.statement_links set last_viewed_at = now(), view_count = view_count + 1
   where customer_id = l.customer_id;

  with clean as (
    select x.created_at, x.server_seq, x.kind, x.amount, x.currency, x.description, x.signed_amount,
           sum(x.signed_amount) over (partition by x.currency order by x.created_at, x.server_seq
                                      rows between unbounded preceding and current row) as running
      from app.transactions x
     where x.customer_id = c.id and x.kind <> 'void'
       and not exists (select 1 from app.transactions v where v.voided_id = x.id)
  ), inp as (
    select * from clean
     where (p_from is null or created_at >= p_from) and (p_to is null or created_at < p_to)
  ), per as (
    select b.currency, b.balance,
           coalesce((select sum(k.signed_amount) from clean k
                      where k.currency = b.currency and p_from is not null and k.created_at < p_from), 0) as opening,
           coalesce((select sum(greatest(i.signed_amount, 0)) from inp i where i.currency = b.currency), 0) as debit,
           coalesce((select sum(greatest(-i.signed_amount, 0)) from inp i where i.currency = b.currency), 0) as credit,
           (select count(*) from inp i where i.currency = b.currency) as cnt
      from app.customer_balances b
     where b.customer_id = c.id
  )
  select jsonb_build_object(
    'store_name',    st.name,
    'branch_name',   br.name,
    'customer_name', c.name,
    'generated_at',  now(),
    'period',        jsonb_build_object('from', p_from, 'to', p_to),
    'theme',         coalesce((select u.theme from app.app_users u
                               where u.store_id = l.store_id and u.user_no = 1), 'classic'),
    'balances', coalesce((
      select jsonb_agg(jsonb_build_object(
               'currency', p.currency,
               'balance',  p.balance,                          -- الرصيد الحالي (customer_balances)
               'opening',  p.opening,                          -- رصيد سابق (مُرحَّل)
               'debit',    p.debit,
               'credit',   p.credit,
               'closing',  p.opening + p.debit - p.credit,     -- الرصيد النهائي للفترة
               'count',    p.cnt)
             order by p.currency)
      from per p), '[]'::jsonb),
    'tx_count', (select count(*) from inp),
    'transactions', coalesce((
      select jsonb_agg(jsonb_build_object(
               'date', t.created_at, 'kind', t.kind, 'amount', t.amount,
               'currency', t.currency, 'description', t.description, 'balance', t.running)
             order by t.created_at desc, t.server_seq desc)
      from (select * from inp order by created_at desc, server_seq desc limit 200) t), '[]'::jsonb),
    'promises', coalesce((
      select jsonb_agg(jsonb_build_object(
               'date', p.promised_date, 'amount', p.amount, 'currency', p.currency)
             order by p.promised_date)
      from app.promises p where p.customer_id = c.id and p.status = 'open'), '[]'::jsonb)
  ) into r;
  return r;
end $$;

revoke execute on function app.public_statement(text, timestamptz, timestamptz) from public, authenticated;
grant execute on function app.public_statement(text, timestamptz, timestamptz) to anon;
