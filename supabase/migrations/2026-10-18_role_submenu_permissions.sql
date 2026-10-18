-- Extend role defaults with explicit submenu-level permissions.
-- Safe to re-run; existing customizations are preserved unless these keys are absent.
begin;
update public.lab_role_templates
set permissions =
  case role_key
    when 'admin' then permissions || '{"analytics.tests.view":true,"analytics.doctors.view":true,"analytics.referrers.view":true,"analytics.outstanding.view":true,"accounts.transactions.view":true,"accounts.payments.view":true,"accounts.collections.view":true,"accounts.category-income.view":true,"accounts.doctor-income.view":true,"accounts.referrer-income.view":true,"accounts.date-income.view":true,"accounts.patient-due.view":true,"accounts.referrer-due.view":true,"accounts.discount-summary.view":true,"accounts.discount-audit.view":true,"accounts.daily-cash.view":true,"accounts.financial.view":true,"accounts.profit-loss.view":true,"settings.templates.manage":true,"settings.configuration.manage":true,"settings.ultrasound.manage":true,"settings.application.manage":true,"settings.invoice.manage":true}'::jsonb
    when 'accounts' then permissions || '{"accounts.transactions.view":true,"accounts.payments.view":true,"accounts.collections.view":true,"accounts.category-income.view":true,"accounts.doctor-income.view":true,"accounts.referrer-income.view":true,"accounts.date-income.view":true,"accounts.patient-due.view":true,"accounts.referrer-due.view":true,"accounts.discount-summary.view":true,"accounts.discount-audit.view":true,"accounts.daily-cash.view":true,"accounts.financial.view":true,"accounts.profit-loss.view":true,"analytics.tests.view":true,"analytics.doctors.view":true,"analytics.referrers.view":true,"analytics.outstanding.view":true}'::jsonb
    when 'reception' then permissions || '{"accounts.transactions.view":true,"accounts.payments.view":true,"accounts.collections.view":true}'::jsonb
    else permissions
  end,
  updated_at=now()
where role_key in ('admin','accounts','reception');
commit;
