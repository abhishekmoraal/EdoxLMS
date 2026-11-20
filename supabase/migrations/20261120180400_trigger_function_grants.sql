-- Trigger functions are not meant to be called through the API.
revoke execute on function public.check_member_seat() from authenticated;
revoke execute on function public.log_member_edit() from authenticated;
revoke execute on function public.check_slot() from authenticated;
