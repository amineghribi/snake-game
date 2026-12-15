/* Kharbga 7x7 client integration. Existing Chkobba handlers remain the fallback. */
(() => {
  const originalCreateRoom = createRoom;
  const originalJoinRoom = joinRoom;
  let selectedGame = 'chkobba', khSession = null, khView = null, khChannel = null;
  let khSelected = null, khBusy = false, khLanguage = 'en';
  const translations = {
    en:{statusWaiting:'WAITING FOR PLAYER',statusPlaying:'LIVE KHARBGA GAME',statusFinished:'GAME FINISHED',placement:'Placement phase',movement:'Movement phase',attacker:'Attacker',defender:'Defender',turn:'Turn',place:'Place your pieces on the board. Players alternate placing 24 pieces each.',move:'Select one of your pieces, then an adjacent empty cell. Move horizontally or vertically.',yourTurn:'YOUR TURN',waiting:'WAITING FOR OPPONENT',pieces:'pieces left',room:'KHARBGA · ROOM ',copy:'Copy invite',leave:'Leave',refresh:'Refresh game',request:'Request exchange',offerFirst:'Offer first piece',offerSecond:'Offer second piece',confirm:'Confirm first offer',decline:'Decline exchange',resign:'Resign',back:'Back to lobby',select:'Select a piece first.',waitingFriend:'Waiting for the second player to join.',exchangeRequested:'Defender requested an exchange. Attacker: select a piece and offer the first piece.',exchangeFirst:'Attacker offered the first piece. Defender: confirm or decline.',exchangeConfirmed:'First offer accepted. Attacker: select a different piece and offer the second piece.',win:' wins!',codeCopied:'Invite copied!',coming:'Rummy interface is not in this frontend revision yet.',error:'Game action failed. Refresh and try again.'},
    ar:{statusWaiting:'في انتظار اللاعب الثاني',statusPlaying:'مباراة خربقة مباشرة',statusFinished:'انتهت المباراة',placement:'مرحلة وضع القطع',movement:'مرحلة الحركة',attacker:'المهاجم',defender:'المدافع',turn:'الدور',place:'ضعوا القطع بالتناوب، 24 قطعة لكل لاعب.',move:'اختر قطعة من قطعك ثم خانة فارغة مجاورة. الحركة أفقية أو عمودية فقط.',yourTurn:'دورك الآن',waiting:'في انتظار المنافس',pieces:'قطع متبقية',room:'الخربقة · الغرفة ',copy:'نسخ رابط الدعوة',leave:'مغادرة',refresh:'تحديث اللعبة',request:'طلب تبادل',offerFirst:'عرض القطعة الأولى',offerSecond:'عرض القطعة الثانية',confirm:'قبول العرض الأول',decline:'رفض التبادل',resign:'استسلام',back:'العودة إلى القائمة',select:'اختر قطعة أولاً.',waitingFriend:'في انتظار انضمام اللاعب الثاني.',exchangeRequested:'طلب المدافع التبادل. على المهاجم اختيار القطعة الأولى.',exchangeFirst:'عرض المهاجم القطعة الأولى. على المدافع القبول أو الرفض.',exchangeConfirmed:'تم قبول العرض الأول. على المهاجم اختيار قطعة ثانية مختلفة.',win:' فاز!',codeCopied:'تم نسخ رابط الدعوة!',coming:'واجهة الرامي غير موجودة في هذه النسخة الحالية.',error:'تعذّر تنفيذ الحركة. حدّث اللعبة وحاول مجدداً.'}
  };
  const tr=k=>translations[khLanguage][k]||translations.en[k]||k;
  const khRpc=async(name,args)=>{const {data,error}=await sb.rpc(name,args);if(error)throw error;return data;};
  const setLog=m=>{if($('khLog'))$('khLog').textContent=m||'';};
  const boardCell=(b,r,c)=>Number(b?.[r*7+c]||0);
  const showKh=()=>{$('lobby').classList.add('hidden');$('game').classList.add('hidden');$('kharbgaGame').classList.remove('hidden');};
  const showLobbyClean=()=>{if(khChannel)sb.removeChannel(khChannel);khChannel=null;khSession=null;khView=null;khSelected=null;khBusy=false;localStorage.removeItem('kharbga_session');$('kharbgaGame').classList.add('hidden');$('game').classList.add('hidden');$('lobby').classList.remove('hidden');history.replaceState({},'',location.pathname);};
  const khLoad=async()=>{if(!khSession)return;khView=await khRpc('kharbga_get_room',{p_code:khSession.code,p_token:khSession.token});showKh();khRender();khSubscribe();};
  const khRefresh=async()=>{if(!khSession)return;khView=await khRpc('kharbga_get_room',{p_code:khSession.code,p_token:khSession.token});khSelected=null;khRender();};
  const khSubscribe=()=>{if(khChannel)sb.removeChannel(khChannel);khChannel=sb.channel('kharbga-room-'+khSession.code).on('postgres_changes',{event:'UPDATE',schema:'public',table:'chk_rooms'},payload=>{if(payload.new?.code===khSession.code)khRefresh().catch(e=>setLog(e.message));}).subscribe();};
  const counts=b=>{let a=0,d=0;for(let i=0;i<49;i++){if(Number(b?.[i])===1)a++;if(Number(b?.[i])===2)d++;}return[a,d];};
  const khRender=()=>{
    if(!khView)return;
    const p=khView.public||{},s=khView.game_state||p,b=p.board||s.board||Array(49).fill(0),players=p.players||[];
    const phase=p.phase||s.phase||'placement',turn=Number(p.turn||s.turn||1),seat=Number(khView.seat),ex=s.exchange||p.exchange||{status:'none'},[a,d]=counts(b);
    $('khRoomLabel').textContent=tr('room')+khView.code;
    $('khStatus').textContent=khView.status==='waiting'?tr('statusWaiting'):khView.status==='finished'?tr('statusFinished'):tr('statusPlaying');
    $('khPhase').textContent=tr(phase);$('khTurn').textContent=tr('turn')+': '+tr(turn===1?'attacker':'defender')+(turn===seat?' · '+tr('yourTurn'):'');
    $('khPieces').textContent=tr('attacker')+': '+a+' · '+tr('defender')+': '+d;
    $('khPlayer1').innerHTML='<strong>'+tr('attacker')+'</strong><small>'+(players[0]?.name||'Seat 1')+'</small>';
    $('khPlayer2').innerHTML='<strong>'+tr('defender')+'</strong><small>'+(players[1]?.name||'Seat 2')+'</small>';
    $('khPlayer1').classList.toggle('active',turn===1);$('khPlayer2').classList.toggle('active',turn===2);
    const boardEl=$('khBoard');boardEl.replaceChildren();const canAct=khView.status==='playing'&&turn===seat&&!khBusy;
    for(let r=0;r<7;r++)for(let c=0;c<7;c++){
      const value=boardCell(b,r,c),cell=document.createElement('button');cell.type='button';cell.className='kh-cell'+(r===3&&c===3?' center':'');
      cell.setAttribute('role','gridcell');cell.setAttribute('aria-label','Row '+(r+1)+', column '+(c+1)+', '+(value===1?'attacker':value===2?'defender':'empty'));
      if(khSelected&&khSelected[0]===r&&khSelected[1]===c)cell.classList.add('selected');
      if(khSelected&&value===0&&Math.abs(khSelected[0]-r)+Math.abs(khSelected[1]-c)===1)cell.classList.add('target');
      if(value){const piece=document.createElement('span');piece.className='kh-piece '+(value===1?'attacker':'defender');cell.appendChild(piece);}
      else if(r===3&&c===3){const mark=document.createElement('span');mark.textContent='✦';mark.style.opacity='.45';cell.appendChild(mark);}
      cell.disabled=!canAct;cell.addEventListener('click',()=>khCellClick(r,c));boardEl.appendChild(cell);
    }
    const defenderTurn=seat===2&&turn===2&&phase==='movement',attackerTurn=seat===1&&turn===1&&phase==='movement';
    $('khExchange').classList.toggle('hidden',!((defenderTurn&&ex.status==='none')||(attackerTurn&&(ex.status==='requested'||ex.status==='confirmed'))));
    $('khExchange').textContent=ex.status==='requested'?tr('offerFirst'):ex.status==='confirmed'?tr('offerSecond'):tr('request');
    $('khConfirm').classList.toggle('hidden',!(seat===2&&turn===2&&ex.status==='first_offered'));
    $('khDecline').classList.toggle('hidden',!(seat===2&&turn===2&&ex.status==='first_offered'));
    $('khResign').classList.toggle('hidden',khView.status!=='playing');$('khBack').classList.toggle('hidden',khView.status!=='finished');
    $('khInstructions').textContent=phase==='placement'?tr('place'):tr('move');
    if(khView.status==='waiting')setLog(tr('waitingFriend'));else if(ex.status==='requested')setLog(tr('exchangeRequested'));else if(ex.status==='first_offered')setLog(tr('exchangeFirst'));else if(ex.status==='confirmed')setLog(tr('exchangeConfirmed'));else setLog(p.last_action||s.last_action||'');
    $('khLang').textContent=khLanguage==='en'?'العربية':'English';$('khCopy').textContent=tr('copy');$('khLeave').textContent=tr('leave');$('khRefresh').textContent=tr('refresh');$('khResign').textContent=tr('resign');$('khBack').textContent=tr('back');$('khConfirm').textContent=tr('confirm');$('khDecline').textContent=tr('decline');$('kharbgaGame').dir=khLanguage==='ar'?'rtl':'ltr';
  };
  const khCellClick=async(r,c)=>{
    if(!khView||khBusy||khView.status!=='playing')return;
    const p=khView.public||{},s=khView.game_state||p,b=p.board||s.board||[],seat=Number(khView.seat),turn=Number(p.turn||s.turn),phase=p.phase||s.phase;
    if(turn!==seat)return;
    const value=boardCell(b,r,c);
    if(phase==='placement'){if(value!==0||(r===3&&c===3))return;await khAction('kharbga_place_piece',{p_code:khSession.code,p_token:khSession.token,p_row:r,p_col:c});return;}
    const ex=s.exchange||{status:'none'};
    if(value===seat){khSelected=[r,c];khRender();return;}
    if(value===0&&khSelected){
      if(ex.status!=='none'){setLog(tr('select'));return;}
      if(s.chain_from&&(s.chain_from[0]!==khSelected[0]||s.chain_from[1]!==khSelected[1])){setLog('Continue with the same capturing piece.');return;}
      await khAction('kharbga_move_piece',{p_code:khSession.code,p_token:khSession.token,p_from_row:khSelected[0],p_from_col:khSelected[1],p_to_row:r,p_to_col:c});
    }
  };
  const khAction=async(name,args)=>{if(khBusy)return;khBusy=true;khRender();try{await khRpc(name,args);await khRefresh();}catch(e){setLog(e?.message||tr('error'));try{await khRefresh();}catch(_){}}finally{khBusy=false;khRender();}};
  const khExchange=async action=>{if(!khSelected){setLog(tr('select'));return;}await khAction('kharbga_exchange',{p_code:khSession.code,p_token:khSession.token,p_action:action,p_row:khSelected[0],p_col:khSelected[1]});};
  const khCreate=async()=>{const name=$('nickname').value.trim();if(!name){err('Enter your nickname first.');return;}try{err('');const data=await khRpc('kharbga_create_room',{p_name:name});khSession={code:data.code,token:data.token};localStorage.setItem('kharbga_session',JSON.stringify(khSession));await khLoad();}catch(e){err(e.message||tr('error'));}};
  const khJoin=async()=>{const name=$('nickname').value.trim(),code=$('roomcode').value.trim().toUpperCase();if(!name){err('Enter your nickname first.');return;}if(code.length!==6){err('Enter the 6-character room code.');return;}try{err('');const data=await khRpc('kharbga_join_room',{p_code:code,p_name:name});khSession={code:data.code,token:data.token};localStorage.setItem('kharbga_session',JSON.stringify(khSession));await khLoad();}catch(e){err(e.message||tr('error'));}};
  createRoom=async()=>selectedGame==='kharbga'?khCreate():selectedGame==='rummy'?err(tr('coming')):originalCreateRoom();
  joinRoom=async()=>selectedGame==='kharbga'?khJoin():selectedGame==='rummy'?err(tr('coming')):originalJoinRoom();
  $('create').onclick=createRoom;$('join').onclick=joinRoom;
  document.querySelectorAll('[data-game]').forEach(btn=>{
    if(btn.dataset.game==='rummy'){btn.disabled=true;btn.textContent='🂡 Rummy · UI pending';btn.title=tr('coming');}
    btn.addEventListener('click',()=>{if(btn.disabled)return;selectedGame=btn.dataset.game;document.querySelectorAll('[data-game]').forEach(x=>x.classList.toggle('selected',x===btn));document.querySelector('#lobby .badge').textContent=selectedGame==='kharbga'?'🇹🇳 TRADITIONAL TUNISIAN STRATEGY GAME':'🇹🇳 THE CLASSIC TUNISIAN CARD GAME';document.querySelector('#lobby h1').innerHTML=selectedGame==='kharbga'?'Kharbga.<br><em>Think ahead.</em>':'One table.<br><em>Your friends.</em>';document.querySelector('#lobby p').textContent=selectedGame==='kharbga'?'Play the traditional 7×7 Tunisian strategy game with a friend online.':'Create a private room, share its code, and play Chkobba together in real time. No account required.';});
  });
  const lobbyLang=$('khLobbyLang').querySelector('button');
  const khSetLobbyLanguage=()=>{if(selectedGame!=='kharbga')return;const ar=khLanguage==='ar';document.querySelector('#lobby .badge').textContent=ar?'🇹🇳 لعبة استراتيجية تونسية':'🇹🇳 TRADITIONAL TUNISIAN STRATEGY GAME';document.querySelector('#lobby h1').innerHTML=ar?'الخربقة.<br><em>فكّر قبل أن تتحرك.</em>':'Kharbga.<br><em>Think ahead.</em>';document.querySelector('#lobby p').textContent=ar?'العب الخربقة التونسية التقليدية 7×7 مع صديق عبر الإنترنت.':'Play the traditional 7×7 Tunisian strategy game with a friend online.';$('nickname').placeholder=ar?'اسم اللاعب':'Your nickname';$('create').textContent=ar?'إنشاء غرفة':'Create a room';$('roomcode').placeholder=ar?'أدخل رمز الغرفة':'Enter room code';$('join').textContent=ar?'الانضمام إلى غرفة':'Join a room';lobbyLang.textContent=ar?'English':'العربية';};
  lobbyLang.onclick=()=>{khLanguage=khLanguage==='en'?'ar':'en';khSetLobbyLanguage();};
  const lang=document.createElement('button');lang.id='khLang';lang.className='secondary';lang.type='button';lang.textContent='العربية';$('khRoomLabel').parentElement.parentElement.appendChild(lang);
  lang.onclick=()=>{khLanguage=khLanguage==='en'?'ar':'en';khRender();};
  $('khExchange').onclick=()=>{const ex=(khView?.game_state||khView?.public||{}).exchange||{},status=ex.status||'none';khExchange(status==='requested'?'offer_first':status==='confirmed'?'offer_second':'request');};
  $('khConfirm').onclick=()=>khAction('kharbga_exchange',{p_code:khSession.code,p_token:khSession.token,p_action:'confirm'});
  $('khDecline').onclick=()=>khAction('kharbga_exchange',{p_code:khSession.code,p_token:khSession.token,p_action:'decline'});
  $('khResign').onclick=()=>{if(confirm('Resign this game?'))khAction('kharbga_resign',{p_code:khSession.code,p_token:khSession.token});};
  $('khLeave').onclick=showLobbyClean;$('khBack').onclick=showLobbyClean;$('khRefresh').onclick=()=>khRefresh().catch(e=>setLog(e.message));
  $('khCopy').onclick=async()=>{const url=location.origin+location.pathname+'?game=kharbga&room='+khSession.code;try{await navigator.clipboard.writeText('Join my Kharbga game: '+khSession.code+' '+url);$('khCopy').textContent=tr('codeCopied');}catch(_){prompt('Copy this Kharbga invite:',url);}};
  const params=new URLSearchParams(location.search);
  if(params.get('game')==='kharbga'){selectedGame='kharbga';document.querySelector('[data-game="kharbga"]').click();if(params.get('room'))$('roomcode').value=params.get('room').toUpperCase();}
  const saved=localStorage.getItem('kharbga_session');
  if(saved){try{khSession=JSON.parse(saved);khLoad().catch(e=>{localStorage.removeItem('kharbga_session');err('Previous Kharbga room expired. Create or join again.');});}catch(_){localStorage.removeItem('kharbga_session');}}
})();