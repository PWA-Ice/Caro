import { supabase, configured } from './config.js';
import { $, $$, toast, showView, modal, esc } from './ui.js';
import { getSession,getProfile,isAdmin,setAuthListener,initAuth,renderProfileForm } from './auth.js';
import { initLeaderboard,loadLeaderboard } from './leaderboard.js';
import { loadAdmin } from './admin.js';
import { GameView,emptyBoard,winnerAt,boardFromMoves,startClock,TURN_SECONDS } from './game.js';
import { chooseMove } from './ai.js';
import { createMatchmakingRoom,createPrivateRoom,joinPrivateRoom,cancelWaitingRoom,fetchRoom,subscribeRoom,unsubscribeRoom,submitMove,timeoutTurn,resignRoom,offerDraw,answerDraw,undoOnline } from './matchmaking.js';
let game, room=null, mode='local', stopClock=null, serverClockOffset=0, moves=[], aiLevel='medium', localHistory=[], searchRoom=null, installPrompt=null, lastFinished=null, localTurnToken=0;
const userId=()=>getSession()?.user?.id;
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
function hideLobby(){['lobby','searching','room-wait','game-area'].forEach(id=>$('#'+id).classList.add('hidden'));}
function showLobby(){stopTimer();unsubscribeRoom();room=null;mode='local';hideLobby();$('#lobby').classList.remove('hidden');}
function stopTimer(){localTurnToken++;if(stopClock){if(typeof stopClock==='function')stopClock();else clearInterval(stopClock);stopClock=null;}}
function beginTimer(roomData){stopTimer();if(!roomData?.turn_started_at||roomData.status!=='playing')return;stopClock=startClock(roomData.turn_started_at,async seconds=>{game.setTimer(seconds);if(seconds===0&&mode==='online'){try{await timeoutTurn(room.id);}catch(e){console.warn(e);}}},serverClockOffset);}
function currentSide(r){return r.player_x===userId()?'X':r.player_o===userId()?'O':null;}
function canPlayRoom(r){return r.status==='playing'&&r[currentSide(r)==='X'?'player_x':'player_o']===userId()&&r.current_turn===currentSide(r);}
async function applyRoom(r){room=r;if(r.status==='waiting'){hideLobby();$('#room-wait').classList.remove('hidden');const random=r.mode==='random';$('#room-wait-eyebrow').textContent=random?'GHÉP NGẪU NHIÊN':'PHÒNG RIÊNG';$('#room-wait-title').textContent=random?'Đang tìm đối thủ...':'Chờ bạn bè tham gia';$('#room-code-display').classList.toggle('hidden',random);$('#copy-room').classList.toggle('hidden',random);$('#room-wait-note').textContent=random?'Bạn sẽ tự động vào bàn cờ khi tìm thấy người chơi khác.':'Gửi mã 6 ký tự này cho bạn bè.';$('#cancel-room').textContent=random?'Hủy tìm trận':'Hủy phòng';$('#room-code-display').textContent=r.room_code||'------';return;}if(r.status==='cancelled'){toast('Phòng đã bị hủy.');showLobby();return;}if(r.status==='playing'||r.status==='finished'){
 mode='online';hideLobby();$('#game-area').classList.remove('hidden');$('#game-mode-title').textContent=r.mode==='private'?'Phòng riêng':'Ghép trận online';$('#game-mode-desc').textContent='Đồng bộ trực tiếp qua Supabase Realtime.';$('#game-room-code').textContent=r.room_code||'—';const x=await profileName(r.player_x),o=await profileName(r.player_o);const side=currentSide(r);game.start({board:r.board||emptyBoard(),turn:r.current_turn,mode:'online',canPlay:canPlayRoom(r),lastMove:r.last_move,players:{x:`${x} · X`,o:`${o} · O`}});$('#current-turn-label').textContent=r.current_turn;beginTimer(r);if(r.status==='finished'&&lastFinished!==r.id){lastFinished=r.id;showResult(r.result,r.winner,{x,o});}if(r.draw_offer_by&&r.draw_offer_by!==userId()&&r.status==='playing'){if(confirm('Đối thủ đề nghị hòa. Bạn có chấp nhận không?'))await answerDraw(r.id,true);else await answerDraw(r.id,false);}}
}
async function profileName(id){if(!id)return'Đang chờ';if(id===userId())return getProfile()?.display_id||'Bạn';const {data}=await supabase.from('profiles').select('display_id').eq('id',id).maybeSingle();return data?.display_id||'Người chơi';}
async function enterOnline(id){mode='online';subscribeRoom(id,r=>{applyRoom(r).catch(e=>console.error(e));});try{await sleep(300);const {data:serverNow}=await supabase.rpc('server_now');if(serverNow)serverClockOffset=new Date(serverNow).getTime()-Date.now();}catch(e){console.warn('Không lấy được giờ máy chủ',e);}room=await fetchRoom(id);await applyRoom(room);}
function showResult(result,winnerId,players={}){stopTimer();const draw=!!result?.draw;$('#result-symbol').textContent=draw?'🤝':'🏆';$('#result-title').textContent=draw?'Ván đấu hòa':'Chiến thắng!';const winnerName=result?.winner_display_id||(winnerId===room?.player_x?players.x:players.o)||'Đối thủ';$('#result-detail').textContent=draw?`Trận đấu giữa ${players.x||'X'} và ${players.o||'O'} kết thúc với kết quả hòa.`:`Người chiến thắng: ${winnerName}. X: ${players.x||result?.x_display_id||'—'} · O: ${players.o||result?.o_display_id||'—'}.`;modal('result-modal');}
function finishLocal(winner,draw=false){stopTimer();const title=draw?'Ván đấu hòa':winner==='X'?'Quân X chiến thắng!':'Quân O chiến thắng!';$('#result-symbol').textContent=draw?'🤝':'🏆';$('#result-title').textContent=title;$('#result-detail').textContent=draw?'Hai người đã kết thúc ván đấu với kết quả hòa.':`${winner==='X'?'Quân X':'Quân O'} đã nối đủ 5 quân liên tiếp.`;modal('result-modal');}
function startLocal(which){mode=which;room=null;moves=[];localHistory=[];hideLobby();$('#game-area').classList.remove('hidden');$('#game-mode-title').textContent=which==='ai'?'Chơi với máy': 'Hai người cùng máy';$('#game-mode-desc').textContent=which==='ai'?`Độ khó: ${{easy:'Dễ',medium:'Trung bình',hard:'Khó'}[aiLevel]}`:'Luân phiên hai người chơi trên cùng thiết bị.';$('#game-room-code').textContent='LOCAL';$('#player-x-name').textContent='Bạn · X';$('#player-o-name').textContent=which==='ai'?'Máy · O':'Người chơi O';game.start({mode:which,canPlay:true,players:{x:'Bạn · X',o:which==='ai'?'Máy · O':'Người chơi O'}});game.setTimer(20);startLocalClock();}
function startLocalClock(){
 // Luôn chuẩn hóa stopClock thành hàm hủy, dùng chung với đồng hồ online.
 stopTimer();
 const token=localTurnToken;
 const deadline=Date.now()+TURN_SECONDS*1000;
 const tick=()=>{
  if(token!==localTurnToken||!game||!['ai','local'].includes(mode))return;
  const seconds=Math.max(0,Math.ceil((deadline-Date.now())/1000));
  game.setTimer(seconds);
  if(seconds===0){
   // Hủy interval trước khi chuyển lượt để không tạo nhiều đồng hồ chạy đồng thời.
   if(stopClock){stopClock();stopClock=null;}
   game.turn=game.turn==='X'?'O':'X';
   game.setTurnStatus(`Hết giờ! Lượt chuyển sang ${game.turn}`);
   if(mode==='ai'&&game.turn==='O')runAI();
   else{
    game.setLocked(false);
    startLocalClock();
   }
  }
 };
 tick();
 if(token===localTurnToken){
  const intervalId=setInterval(tick,200);
  stopClock=()=>clearInterval(intervalId);
 }
}
function runAI(){
 if(mode!=='ai'||game.turn!=='O')return;
 stopTimer();
 game.setLocked(true);
 game.setTurnStatus('Đến lượt máy · Máy đang suy nghĩ…');
 // Đồng hồ vẫn chạy trong lượt O; AI chỉ cần một khoảng ngắn để tính nước đi.
 startLocalClock();
 const token=localTurnToken;
 const boardAtStart=game.board;
 setTimeout(()=>{
  if(mode!=='ai'||token!==localTurnToken||game.turn!=='O'||game.board!==boardAtStart)return;
  let move;
  try{move=chooseMove(game.board,aiLevel);}catch(error){console.error('AI error:',error);}
  let [y,x]=move||[];
  if(!Number.isInteger(y)||!Number.isInteger(x)||y<0||y>=15||x<0||x>=15||game.board[y][x]){
   outer:for(let r=0;r<15;r++)for(let c=0;c<15;c++)if(!game.board[r][c]){y=r;x=c;break outer;}
  }
  if(!Number.isInteger(y)||!Number.isInteger(x)){finishLocal(null,true);return;}
  stopTimer();
  game.applyMove(y,x,'O','X');
  if(winnerAt(game.board,y,x)){finishLocal('O');return;}
  if(game.board.flat().every(Boolean)){finishLocal(null,true);return;}
  game.setLocked(false);
  startLocalClock();
 },120);
}
function onLocalMove(r,c){if(mode==='ai'&&game.turn!=='X')return;const p=game.turn;localHistory.push({board:game.board.map(row=>row.slice()),turn:p,last:game.last});game.applyMove(r,c,p,p==='X'?'O':'X');if(winnerAt(game.board,r,c)){finishLocal(p);return;}if(game.board.flat().every(Boolean)){finishLocal(null,true);return;}if(mode==='ai'&&game.turn==='O')runAI();else startLocalClock();}
async function onOnlineMove(r,c){if(!room||!canPlayRoom(room))return;game.setLocked(true);try{await submitMove(room.id,r,c);}catch(e){toast(e.message);game.setLocked(false);}}
async function handleMatchmaking(){if(!getSession())return toast('Bạn cần đăng nhập để ghép trận.');hideLobby();$('#searching').classList.remove('hidden');try{const data=await createMatchmakingRoom();searchRoom=data.room_id||data.id||data;if(typeof searchRoom==='object')searchRoom=searchRoom.room_id||searchRoom.id;await enterOnline(searchRoom);}catch(e){showLobby();toast(e.message);}}
async function cancelSearch(){if(searchRoom){try{await cancelWaitingRoom(searchRoom);}catch(e){console.warn(e);}}searchRoom=null;showLobby();}
async function startPrivate(){if(!getSession())return toast('Đăng nhập để tạo phòng riêng.');try{const data=await createPrivateRoom();const id=data.room_id||data.id;searchRoom=id;await enterOnline(id);}catch(e){toast(e.message);}}
async function joinPrivate(){const code=$('#join-code').value.trim().toUpperCase();if(code.length!==6)return toast('Nhập mã phòng gồm 6 ký tự.');try{const data=await joinPrivateRoom(code);const id=data.room_id||data.id;await enterOnline(id);}catch(e){toast(e.message);}}
async function onUndo(){if(mode==='online'){try{await undoOnline(room.id);}catch(e){toast(e.message);}return;}if(!localHistory.length)return toast('Không có nước đi để hoàn tác.');const prev=localHistory.pop();game.replaceBoard(prev.board,prev.turn,prev.last);game.setLocked(false);if(mode!=='online')startLocalClock();}
async function onResign(){if(!confirm('Bạn chắc chắn muốn xin thua?'))return;if(mode==='online'){try{await resignRoom(room.id);}catch(e){toast(e.message);}}else finishLocal(game.turn==='X'?'O':'X');}
async function onDraw(){if(mode==='online'){if(room.draw_offer_by&&room.draw_offer_by!==userId()){try{await answerDraw(room.id,true);}catch(e){toast(e.message);}}else{try{await offerDraw(room.id);toast('Đã gửi lời mời cầu hòa.');}catch(e){toast(e.message);}}}else if(confirm('Kết thúc ván đấu với kết quả hòa?'))finishLocal(null,true);}
function bindGame(){game=new GameView({onMove:(r,c)=>mode==='online'?onOnlineMove(r,c):onLocalMove(r,c),onUndo,onResign,onDraw,onLeave:()=>{if(mode==='online'&&room?.status==='waiting')cancelSearch();else showLobby();}});}
function bindNavigation(){$$('[data-view]').forEach(b=>b.onclick=()=>{const view=b.dataset.view;showView(view);if(view==='leaderboard')loadLeaderboard();if(view==='settings')renderProfileForm();if(view==='admin')loadAdmin();});$('#menu-toggle').onclick=()=>$('#main-nav').classList.toggle('open');}
function bindPWA(){window.addEventListener('beforeinstallprompt',e=>{e.preventDefault();installPrompt=e;$('#install-app').disabled=false;});$('#install-app').onclick=async()=>{if(!installPrompt)return toast('Dùng menu trình duyệt → Cài đặt ứng dụng hoặc Thêm vào màn hình chính.');installPrompt.prompt();await installPrompt.userChoice;installPrompt=null;};if('serviceWorker'in navigator&&location.protocol!=='file:')navigator.serviceWorker.register('./sw.js').catch(console.warn);}
function bindUI(){$('#find-match').onclick=handleMatchmaking;$('#cancel-search').onclick=cancelSearch;$('#create-room').onclick=startPrivate;$('#join-room').onclick=joinPrivate;$('#cancel-room').onclick=cancelSearch;$('#copy-room').onclick=()=>navigator.clipboard?.writeText($('#room-code-display').textContent).then(()=>toast('Đã sao chép mã phòng.'));$('#start-ai').onclick=()=>{aiLevel=$('#ai-level').value;startLocal('ai');};$('#start-local').onclick=()=>startLocal('local');$('#close-result').onclick=()=>{modal('result-modal',false);showLobby();};$('#back-home').onclick=()=>{modal('result-modal',false);showLobby();};$('#play-again').onclick=()=>{const wasOnline=mode==='online';modal('result-modal',false);if(wasOnline){showLobby();handleMatchmaking();}else startLocal(mode==='ai'?'ai':'local');};$('#next-match').onclick=()=>{modal('result-modal',false);showLobby();handleMatchmaking();};$('#sound-toggle').onchange=e=>game.sound=e.target.checked;}
function connection(ok,msg){$('#connection-label').textContent=msg;$('#supabase-status').textContent=msg;$('#supabase-status').style.color=ok?'#14B8A6':'#fb7185';}
async function init(){bindNavigation();bindGame();bindUI();bindPWA();initAuth();initLeaderboard();if(!configured){connection(false,'Chưa cấu hình Supabase');toast('Hãy cấu hình SUPABASE_URL và SUPABASE_ANON_KEY trong js/config.js.');}else{try{const {error}=await supabase.from('profiles').select('id').limit(1);if(error)throw error;connection(true,'Đã kết nối');}catch(e){connection(false,'Không kết nối được');console.error(e);}}
 setAuthListener(async(_session,profile)=>{if(profile){$('#admin-nav').classList.toggle('hidden',profile.role!=='admin');renderProfileForm();if(isAdmin()&&$('#view-admin').classList.contains('active'))loadAdmin();}else{$('#admin-nav').classList.add('hidden');$('#profile-form').innerHTML='<p class="muted">Đăng nhập để chỉnh sửa hồ sơ.</p>';}});
}
init();
