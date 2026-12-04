-- Security definer functions are executable by PUBLIC by default, so signed-out (anon) callers could reach them.
-- Each one already refuses an unknown caller inside, but anon should not reach them at all.
-- Client functions: signed-in users only. Trigger functions: nobody calls them directly.
-- get_app_config stays open to anon (the start screen reads maintenance mode and the minimum version before login).
do $$
declare
  fn text;
  client_functions text[] := array[
    'admin_add_admin(text, text, jsonb)',
    'admin_add_extra_seats(uuid, integer, text)',
    'admin_backup_status()',
    'admin_delete_library(uuid, text)',
    'admin_disconnect_drive()',
    'admin_extend_subscription(uuid, integer, integer, date, text)',
    'admin_list_admins()',
    'admin_record_offline_payment(uuid, text, uuid, integer, integer, numeric, text)',
    'admin_remove_admin(text)',
    'admin_save_settings(jsonb)',
    'admin_set_library_plan(uuid, uuid, integer)',
    'admin_set_permissions(text, jsonb)',
    'cancel_scheduled_plan_change(uuid)',
    'create_subscription_order(uuid, text, uuid, integer, integer, text)',
    'current_email()',
    'get_attendance_qr(uuid)',
    'get_my_roles()',
    'has_admin_permission(text)',
    'mark_attendance_manual(uuid)',
    'quote_subscription(uuid, text, uuid, integer, integer)',
    'regenerate_attendance_qr(uuid)',
    'register_session(text, text)',
    'reset_attendance_device(uuid)',
    'save_my_profile(text, text)',
    'set_attendance_radius(uuid, integer)',
    'subscription_status(timestamptz, boolean)'
  ];
  trigger_functions text[] := array[
    'check_library_limit()',
    'check_staff_limit()',
    'copy_subscription_to_library()',
    'create_library_subscription()',
    'enforce_seat_limit()',
    'on_auth_session_created()',
    'on_auth_session_ended()',
    'prepare_library_subscription()'
  ];
begin
  foreach fn in array client_functions loop
    execute format('grant execute on function public.%s to authenticated', fn);
    execute format('revoke execute on function public.%s from public, anon', fn);
  end loop;
  foreach fn in array trigger_functions loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', fn);
  end loop;
end $$;
