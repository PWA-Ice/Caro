import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.49.1';
// Dán thông tin Project Settings > API của bạn vào đây. Chỉ dùng anon/publishable key ở frontend, tuyệt đối không dùng service_role.
export const SUPABASE_URL = 'https://xeagwbdysnfnllkfmnwr.supabase.co';
export const SUPABASE_ANON_KEY = 'sb_publishable_fJR1_9wce2wNFzics3Axlg_8baO15K9';
export const configured = SUPABASE_URL.startsWith('https://') && !SUPABASE_URL.includes('YOUR_PROJECT') && SUPABASE_ANON_KEY !== 'YOUR_SUPABASE_ANON_KEY';
export const supabase = configured ? createClient(SUPABASE_URL, SUPABASE_ANON_KEY, { auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true }, realtime: { params: { eventsPerSecond: 10 } } }) : null;
export const AVATARS = { 'avatar-1':'✦', 'avatar-2':'◈', 'avatar-3':'❖' };
