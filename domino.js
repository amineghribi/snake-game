// Double-Six Draw Domino multiplayer client. All game rules are enforced by Supabase RPCs.
let dominoSelectedTile=null;
let dominoLang='en';
let dominoNotice=null,dominoNoticeError=false;
const dominoLobbyDefaults={badge:document.querySelector('#lobby .badge').textContent,title:document.querySelector('#lobby h1').innerHTML,text:document.querySelector('#lobby p').textContent};
const dominoI18n={
  en:{waiting:'Waiting for players',playing:'Your turn',opponent:'Waiting for opponent',round:'Round finished',finished:'Match finished',
    chain:'DOMINO CHAIN',hand:'YOUR TILES',left:'Play on left',right:'Play on right',draw:'Draw tile',pass:'Pass',
    stock:'Stock',copy:'Copy invite',copied:'Copied!',leave:'Leave',refresh:'Refresh game',next:'Next round',back:'Back to lobby',
    noTiles:'No tiles in your hand.',select:'Select a tile, then choose an end.',drawHint:'No playable tile. Draw from the stock.',
    passHint:'No playable tile and only two tiles remain. You may pass.',yourTurn:'Your turn · choose a tile or draw',
    wait:'Waiting for your turn',waitingStart:'Waiting for players to join…',roundWon:'Round complete',matchWon:'You reached the target score!',
    points:'points',seat:'Player',you:'YOU',leftEnd:'Left',rightEnd:'Right',empty:'No tiles',tile:'tile'},
  ar:{waiting:'في انتظار اللاعبين',playing:'دورك',opponent:'في انتظار اللاعب التالي',round:'انتهت الجولة',finished:'انتهت المباراة',
    chain:'سلسلة الدومينو',hand:'حجارتك',left:'العب على اليسار',right:'العب على اليمين',draw:'اسحب حجرًا',pass:'مرّر',
    stock:'المخزون',copy:'انسخ الدعوة',copied:'تم النسخ!',leave:'مغادرة',refresh:'تحديث اللعبة',next:'الجولة التالية',back:'العودة إلى القائمة',
    noTiles:'لا توجد حجارة في يدك.',select:'اختر حجرًا ثم حدّد جهة اللعب.',drawHint:'لا تملك حجرًا صالحًا. اسحب من المخزون.',
    passHint:'لا تملك حجرًا صالحًا ولم يبقَ إلا حجران. يمكنك المرور.',yourTurn:'دورك · اختر حجرًا أو اسحب',
    wait:'في انتظار دورك',waitingStart:'في انتظار انضمام اللاعبين…',roundWon:'اكتملت الجولة',matchWon:'وصلت إلى النقاط المطلوبة!',
    points:'نقطة',seat:'اللاعب',you:'أنت',leftEnd:'يسار',rightEnd:'يمين',empty:'لا توجد حجارة',tile:'حجر'}
};
const dominoT=k=>dominoI18n[dominoLang][k]||k;
function dominoApplyLobbyLanguage(){
  if(selectedGame!=='domino')return;
  const ar=dominoLang==='ar';
  $('lobby').dir=ar?'rtl':'ltr';
  document.querySelector('#lobby .badge').textContent=ar?'🇹🇳 لعبة الدومينو · متعددة اللاعبين':'🇹🇳 DOMINO · MULTIPLAYER';
  document.querySelector('#lobby h1').innerHTML=ar?'دومينو.<br><em>العب مع أصدقائك.</em>':'Dominoes.<br><em>Play with friends.</em>';
  document.querySelector('#lobby p').textContent=ar?'اختر عدد اللاعبين، أنشئ غرفة خاصة وشارك الرمز مع أصدقائك.':'Choose your player count, create a private room, and share its code with friends.';
  $('nickname').placeholder=ar?'اسم اللاعب':'Your nickname';
  $('create').textContent=ar?'إنشاء غرفة':'Create a room';
  $('roomcode').placeholder=ar?'أدخل رمز الغرفة':'Enter room code';
  $('join').textContent=ar?'الانضمام إلى غرفة':'Join a room';
  $('lobbyHint').textContent=ar?'دومينو مزدوجة الستة · من لاعبين إلى أربعة · نقاط فردية':'Double-Six Draw · 2–4 players · individual scoring';
  $('dominoOptions').querySelector('label').textContent=ar?'عدد اللاعبين في غرفة الدومينو':'Players in your Domino room';
  $('dominoOptions').querySelector('.hint').textContent=ar?'دومينو مزدوجة الستة · نقاط فردية · العربية والإنجليزية':'Double-Six Draw · Individual scoring · Arabic / English';
  $('dominoLobbyLang').querySelector('button').textContent=ar?'English':'العربية';
}
function dominoSetLanguage(lang){
  dominoLang=lang;
  const root=$('dominoGame');if(root)root.dir=lang==='ar'?'rtl':'ltr';
  $('dominoLanguage').textContent=lang==='ar'?'English':'العربية';
  dominoApplyLobbyLanguage();
  dominoRender();
}
function dominoSetMessage(message,isError=false){
  dominoNotice=message||null;dominoNoticeError=!!isError;
  const el=$('dominoLog');if(!el)return;
  el.textContent=dominoNotice||'';el.classList.toggle('error',dominoNoticeError);
}
document.querySelector('[data-game="domino"]').addEventListener('click',()=>{
  $('dominoLobbyLang').classList.remove('hidden');
  dominoApplyLobbyLanguage();
});
document.querySelectorAll('.game-choice').forEach(btn=>{
  if(btn.dataset.game==='domino')return;
  btn.addEventListener('click',()=>{
    $('dominoLobbyLang').classList.add('hidden');
    $('lobby').dir='ltr';
    document.querySelector('#lobby .badge').textContent=dominoLobbyDefaults.badge;
    document.querySelector('#lobby h1').innerHTML=dominoLobbyDefaults.title;
    document.querySelector('#lobby p').textContent=dominoLobbyDefaults.text;
    $('nickname').placeholder='Your nickname';
    $('create').textContent='Create a room';
    $('roomcode').placeholder='Enter room code';
    $('join').textContent='Join a room';
  });
});
$('dominoLobbyLang').querySelector('button').addEventListener('click',()=>dominoSetLanguage(dominoLang==='en'?'ar':'en'));

function dominoIsPlayable(tile,left,right){
  return Number(tile.a)===Number(left)||Number(tile.b)===Number(left)||
    Number(tile.a)===Number(right)||Number(tile.b)===Number(right);
}
function dominoTileNode(tile,chainTile=false){
  const left=chainTile?(tile.left_value??tile.a):tile.a;
  const right=chainTile?(tile.right_value??tile.b):tile.b;
  const el=document.createElement('div');
  el.className='domino-tile'+(Number(left)===Number(right)?' is-double':'');
  el.setAttribute('aria-label',left+'|'+right);
  const a=document.createElement('span'),b=document.createElement('span');
  a.className='domino-face';b.className='domino-face';a.textContent=left;b.textContent=right;
  el.append(a,b);return el;
}
function dominoHandTile(tile,playable){
  const el=document.createElement('button');el.type='button';el.className='domino-tile domino-hand-tile';
  if(tile.id===dominoSelectedTile)el.classList.add('selected');
  if(!playable)el.classList.add('unplayable');
  const a=document.createElement('span'),b=document.createElement('span');
  a.className='domino-face';b.className='domino-face';a.textContent=tile.a;b.textContent=tile.b;el.append(a,b);
  el.disabled=busy||view?.status!=='playing'||view.public?.phase!=='playing'||Number(view.public?.turn)!==Number(view.seat);
  el.title=(tile.a+'|'+tile.b)+(playable?' · playable':'');
  el.onclick=()=>{dominoSelectedTile=dominoSelectedTile===tile.id?null:tile.id;dominoRender();};
  return el;
}
async function dominoLoadRoom(){
  if(!current)return;
  const seq=++viewRequest;
  const data=await rpc('domino_get_room',{p_code:current.code,p_token:current.token});
  if(seq!==viewRequest)return;
  view=data;dominoSelectedTile=null;showGame();dominoRender();subscribe();
}
function dominoRender(){
  if(!view||!$('dominoGame'))return;
  const p=view.public||{},players=p.players||[],hand=view.my_hand||[];
  const left=Number(p.open_left),right=Number(p.open_right),myTurn=view.status==='playing'&&p.phase==='playing'&&Number(p.turn)===Number(view.seat);
  const hasPlayable=hand.some(t=>dominoIsPlayable(t,left,right));
  const selected=hand.find(t=>t.id===dominoSelectedTile);
  const canLeft=!!selected&&(Number(selected.a)===left||Number(selected.b)===left);
  const canRight=!!selected&&(Number(selected.a)===right||Number(selected.b)===right);
  $('dominoRoomLabel').textContent='ROOM '+view.code;
  $('dominoStatus').textContent=view.status==='waiting'?dominoT('waiting'):view.status==='finished'?dominoT('finished'):p.phase==='round_finished'?dominoT('round'):'DOUBLE-SIX · DRAW';
  $('dominoTurn').textContent=view.status==='waiting'
    ?dominoT('waitingStart')
    :view.status==='finished'?dominoT('finished')
    :p.phase==='round_finished'?dominoT('round')
    :myTurn?dominoT('yourTurn'):dominoT('wait')+' · '+(players[(Number(p.turn)||1)-1]?.name||dominoT('seat')+' '+p.turn);
  $('dominoTableLabel').textContent=dominoT('chain');
  $('dominoLeftEnd').textContent=dominoT('leftEnd')+': '+(Number.isFinite(left)?left:'—');
  $('dominoRightEnd').textContent=dominoT('rightEnd')+': '+(Number.isFinite(right)?right:'—');
  $('dominoStock').textContent=dominoT('stock')+': '+(p.stock_count??view.deck_count??0);
  $('dominoPlayers').replaceChildren(...Array.from({length:view.max_players||p.max_players||2},(_,i)=>{
    const player=players[i],el=document.createElement('div');el.className='domino-player'+(Number(p.turn)===i+1&&p.phase==='playing'?' active':'');
    const name=document.createElement('strong');name.textContent=player?.name||dominoT('seat')+' '+(i+1);
    const meta=document.createElement('small');meta.textContent=player?(dominoT('seat')+' '+(i+1)+(Number(view.seat)===i+1?' · '+dominoT('you'):'')):'Waiting…';
    el.append(name,meta);return el;
  }));
  $('dominoScores').replaceChildren(...Array.from({length:view.max_players||p.max_players||2},(_,i)=>{
    const player=players[i],el=document.createElement('div');el.className='domino-score';
    const name=document.createElement('span');name.textContent=player?.name||dominoT('seat')+' '+(i+1);
    const score=document.createElement('strong');score.textContent=(p.scores||[0,0,0,0])[i]||0;
    el.append(name,score);return el;
  }));
  const chain=p.chain||[];
  $('dominoChain').replaceChildren(...chain.map(t=>dominoTileNode(t,true)));
  $('dominoHandTitle').textContent=dominoT('hand')+' · '+hand.length+' '+dominoT('tile')+(hand.length===1?'':'s');
  $('dominoHand').replaceChildren(...hand.map(t=>dominoHandTile(t,dominoIsPlayable(t,left,right))));
  $('dominoPlayLeft').textContent=dominoT('left');$('dominoPlayRight').textContent=dominoT('right');
  $('dominoDraw').textContent=dominoT('draw');$('dominoPass').textContent=dominoT('pass');
  $('dominoCopy').textContent=dominoT('copy');$('dominoLeave').textContent=dominoT('leave');
  $('dominoRefresh').textContent=dominoT('refresh');$('dominoNextRound').textContent=dominoT('next');
  $('dominoRematch').textContent=dominoT('back');
  $('dominoPlayLeft').disabled=busy||!myTurn||!canLeft;
  $('dominoPlayRight').disabled=busy||!myTurn||!canRight;
  const stockCount=Number(p.stock_count??view.deck_count??0);
  $('dominoDraw').disabled=busy||!myTurn||hasPlayable||stockCount<=2;
  $('dominoPass').disabled=busy||!myTurn||hasPlayable||stockCount>2;
  $('dominoNextRound').classList.toggle('hidden',!(view.status==='playing'&&p.phase==='round_finished'));
  $('dominoRematch').classList.toggle('hidden',view.status!=='finished');
  $('dominoLog').textContent=dominoNotice||p.last_action||(view.status==='waiting'?dominoT('waitingStart'):myTurn?dominoT('yourTurn'):dominoT('wait'));
  $('dominoLog').classList.toggle('error',dominoNoticeError);
}
async function dominoAction(fn,args){
  if(busy||!current)return;
  busy=true;dominoRender();const seq=++viewRequest;
  try{
    const updated=await rpc(fn,{p_code:current.code,p_token:current.token,...args});
    if(seq===viewRequest){view=updated;dominoSelectedTile=null;dominoNotice=null;dominoNoticeError=false;}
    dominoRender();
  }catch(e){
    dominoSetMessage(e?.message||'Move rejected. Refresh and try again.',true);
    try{await refreshRoom()}catch(_){}
  }finally{busy=false;dominoRender();}
}
function dominoPlay(end){
  if(!dominoSelectedTile)return;
  dominoAction('domino_play_tile',{p_tile_id:dominoSelectedTile,p_end:end});
}
$('dominoPlayLeft').addEventListener('click',()=>dominoPlay('left'));
$('dominoPlayRight').addEventListener('click',()=>dominoPlay('right'));
$('dominoDraw').addEventListener('click',()=>dominoAction('domino_draw_tile',{}));
$('dominoPass').addEventListener('click',()=>dominoAction('domino_pass_turn',{}));
$('dominoNextRound').addEventListener('click',()=>dominoAction('domino_next_round',{}));
$('dominoRefresh').addEventListener('click',async()=>{try{await refreshRoom()}catch(e){dominoSetMessage(e.message,true);}});
$('dominoLanguage').addEventListener('click',()=>dominoSetLanguage(dominoLang==='en'?'ar':'en'));
$('dominoCopy').addEventListener('click',async()=>{
  const link=location.origin+location.pathname+'?room='+current.code+'&game=domino';
  try{await navigator.clipboard.writeText('Join my Domino room '+current.code+' : '+link);$('dominoCopy').textContent=dominoT('copied');setTimeout(()=>{$('dominoCopy').textContent=dominoT('copy');},1800);}
  catch(e){prompt('Copy this Domino invite:',link);}
});
$('dominoLeave').addEventListener('click',()=>{localStorage.removeItem('chk_session');history.replaceState({},'',location.pathname);showLobby();});
$('dominoRematch').addEventListener('click',()=>{localStorage.removeItem('chk_session');showLobby();});
