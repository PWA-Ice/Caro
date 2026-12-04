import { supabase } from './config.js';
import { getSession } from './auth.js';
import { $, toast } from './ui.js';
export let activeRoom=null, roomChannel=null, roomListener=null;
const roomSelect='id,room_code,status,player_x,player_o,current_turn,board,turn_started_at,mode,winner,result,draw_offer_by,created_at';
export async function createMatchmakingRoom(){if(!getSession())throw new Error('Bạn cần đăng nhập để ghép trận.');const {data,error}=await supabase.rpc('matchmake');if(error)throw error;return data;}
export async function createPrivateRoom(){if(!getSession())throw new Error('Bạn cần đăng nhập để tạo phòng.');const {data,error}=await supabase.rpc('create_private_room');if(error)throw error;return data;}
export async function joinPrivateRoom(code){if(!getSession())throw new Error('Bạn cần đăng nhập để vào phòng.');const {data,error}=await supabase.rpc('join_private_room',{p_code:code.trim().toUpperCase()});if(error)throw error;return data;}
export async function cancelWaitingRoom(roomId){const {error}=await supabase.rpc('cancel_waiting_room',{p_room_id:roomId});if(error)throw error;}
export async function fetchRoom(id){const {data,error}=await supabase.from('rooms').select(roomSelect).eq('id',id).single();if(error)throw error;return data;}
export function subscribeRoom(id,callback){unsubscribeRoom();roomListener=callback;roomChannel=supabase.channel(`room-${id}`).on('postgres_changes',{event:'*',schema:'public',table:'rooms',filter:`id=eq.${id}`},payload=>{if(payload.new)callback(payload.new);}).on('postgres_changes',{event:'*',schema:'public',table:'moves',filter:`room_id=eq.${id}`},async()=>{try{callback(await fetchRoom(id));}catch(e){console.error(e);}}).subscribe();return roomChannel;}
export function unsubscribeRoom(){if(roomChannel)supabase.removeChannel(roomChannel);roomChannel=null;roomListener=null;}
export async function submitMove(roomId,row,col){const {data,error}=await supabase.rpc('play_move',{p_room_id:roomId,p_row:row,p_col:col});if(error)throw error;return data;}
export async function timeoutTurn(roomId){const {data,error}=await supabase.rpc('advance_timeout',{p_room_id:roomId});if(error&&error.code!=='P0001')throw error;return data;}
export async function resignRoom(roomId){const {data,error}=await supabase.rpc('resign_room',{p_room_id:roomId});if(error)throw error;return data;}
export async function offerDraw(roomId){const {data,error}=await supabase.rpc('offer_draw',{p_room_id:roomId});if(error)throw error;return data;}
export async function answerDraw(roomId,accept){const {data,error}=await supabase.rpc('answer_draw',{p_room_id:roomId,p_accept:accept});if(error)throw error;return data;}
export async function undoOnline(roomId){const {data,error}=await supabase.rpc('undo_move',{p_room_id:roomId});if(error)throw error;return data;}
