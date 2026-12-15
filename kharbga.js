/* Kharbga 7x7 client. Integrates with the current Chkobba + Rummy lobby and room lifecycle. */
(() => {
  const originalCreateRoom=createRoom, originalJoinRoom=joinRoom, originalLoadRoom=loadRoom;
  const originalRefreshRoom=refreshRoom, originalShowGame=showGame, originalShowLobby=showLobby;
  let khView=null, khChannel=null, khSelected=null, khBusy=false, khLanguage='en';
  const defaults={
    badge:document.querySelector('#lobby .badge').textContent,
    title:document.querySelector('#lobby h1').innerHTML,
    text:document.querySelector('#lobby p').textContent
  };
  const translations={
    en:{waiting:'WAITING FOR PLAYER',playing:'LIVE KHARBGA GAME',finished:'GAME FINISHED',placement:'Placement phase',movement:'Movement phase',attacker:'Attacker',defender:'Defender',turn:'Turn',place:'Players alternate placing 24 pieces each. The central Malha stays empty.',move:'Select one of your pieces, then an adjacent empty cell. Move horizontally or vertically.',yourTurn:'YOUR TURN',room:'KHARBGA · ROOM ',copy:'Copy invite',leave:'Leave',refresh:'Refresh game',request:'Request exchange',offerFirst:'Offer first piece',offerSecond:'Offer second piece',confirm:'Confirm first offer',decline:'Decline exchange',resign:'Resign',back:'Back to lobby',select:'Select a piece first.',waitingFriend:'Waiting for the second player to join.',exchangeRequested:'Defender requested an exchange. Attacker: select a piece and offer the first piece.',exchangeFirst:'Attacker offered the first piece. Defender: confirm or decline.',exchangeConfirmed:'First offer accepted. Attacker: select a different piece and offer the second piece.',copied:'Invite copied!',error:'Game action failed. Refresh and try again.'},
    ar:{waiting:'في انتظار اللاعب الثاني',playing:'مباراة خربقة مباشرة',finished:'انتهت المباراة',placement:'مرحلة وضع القطع',movement:'مرحلة الحركة',attacker:'المهاجم',defender:'المدافع',turn:'الدور',place:'يضع اللاعبان 24 قطعة بالتناوب. يجب أن تبقى المالحة الوسطى فارغة.',move:'اختر قطعة من قطعك ثم خانة فارغة مجاورة. الحركة أفقية أو عمودية فقط.',yourTurn:'دورك الآن',room:'الخربقة · الغرفة ',copy:'نسخ رابط الدعوة',leave:'مغادرة',refresh:'تحديث اللعبة',request:'طلب تبادل',offerFirst:'عرض القطعة الأولى',offerSecond:'عرض القطعة الثانية',confirm:'قبول العرض الأول',decline:'رفض التبادل',resign:'استسلام',back:'العودة إلى القائمة',select:'اختر قطعة أولاً.',waitingFriend:'في انتظار انضمام اللاعب الثاني.',exchangeRequested:'طلب المدافع التبادل. على المهاجم اختيار القطعة الأولى.',exchangeFirst:'عرض المهاجم القطعة الأولى. على المدافع القبول أو الرفض.',exchangeConfirmed:'تم قبول العرض الأول. على المهاجم اختيار قطعة ثانية مختلفة.',copied:'تم نسخ رابط الدعوة!',error:'تعذّر تنفيذ الحركة. حدّث اللعبة وحاول مجدداً.'}
  };
  const tr=k=>translations[khLanguage][k]||translations.en[k]||k;
  const khRpc=async(name,args)=>{const {data,error}=await sb.rpc(name,args);if(error)throw error;return data;};
  const boardCell=(b,r,c)=>Number(b?.[r*7+c]||0);
  const setLog=m=>{if($('khLog'))$('khLog').textContent=m||'';};
  const showKh=()=>{$('lobby').classList.add('hidden');$('game').classList.add('hidden');$('rummyGame').classList.add('hidden');$('kharbgaGame').classList.remove('hidden');};
  const khSubscribe=()=>{if(khChannel)sb.removeChannel(khChannel);khChannel=sb.channel('kharbga-room-'+current.code).on('postgres_changes',{event:'UPDATE',schema:'public',table:'chk_rooms'},payload=>{if(payload.new?.code===current.code)khRefresh().catch(e=>setLog(e.message));}).subscribe();};
  const khLoad=async()=>{if(!current)return;khView=await khRpc('kharbga_get_room',{p_code:current.code,p_token:current.token});view=khView;showKh();khRender();khSubscribe();};
  const khRefresh=async()=>{if(!current)return null;khView=await khRpc('kharbga_get_room',{p_code:current.code,p_token:current.token});view=khView;khSelected=null;khRender();return khView;};
  const counts=b=>{let a=0,d=0;for(let i=0;i<49;i++){if(Number(b?.[i])===1)a++;if(Number(b?.[i])===2)d++;}return[a,d];};
  const khRender=()=>{
    if(!khView)return;
    const p=khView.public||{},s=khView.game_state||p,b=p.board||s.board||Array(49).fill(0),players=p.players||[];
    const phase=p.phase||s.phase||'placement',turn=Number(p.turn||s.turn||1),seat=Number(khView.seat),ex=s.exchange||p.exchange||{status:'none'},[a,d]=counts(b);
    $('khRoomLabel').textContent=tr('room')+khView.code;
    $('khStatus').textContent=khView.status==='waiting'?tr('waiting'):khView.status==='finished'?tr('finished'):tr('playing');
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
  const khAction=async(name,args)=>{if(khBusy)return;khBusy=true;khRender();try{await khRpc(name,args);await khRefresh();}catch(e){setLog(e?.message||tr('error'));try{await khRefresh();}catch(_){}}finally{khBusy=false;khRender();}};
  const khCellClick=async(r,c)=>{
    if(!khView||khBusy||khView.status!=='playing')return;
    const p=khView.public||{},s=khView.game_state||p,b=p.board||s.board||[],seat=Number(khView.seat),turn=Number(p.turn||s.turn),phase=p.phase||s.phase;
    if(turn!==seat)return;
    const value=boardCell(b,r,c);
    if(phase==='placement'){if(value!==0||(r===3&&c===3))return;await khAction('kharbga_place_piece',{p_code:current.code,p_token:current.token,p_row:r,p_col:c});return;}
    const ex=s.exchange||{status:'none'};
    if(value===seat){khSelected=[r,c];khRender();return;}
    if(value===0&&khSelected){
      if(ex.status!=='none'){setLog(tr('select'));return;}
      if(s.chain_from&&(s.chain_from[0]!==khSelected[0]||s.chain_from[1]!==khSelected[1])){setLog('Continue with the same capturing piece.');return;}
      await khAction('kharbga_move_piece',{p_code:current.code,p_token:current.token,p_from_row:khSelected[0],p_from_col:khSelected[1],p_to_row:r,p_to_col:c});
    }
  };
  const khExchange=async action=>{if(!khSelected){setLog(tr('select'));return;}await khAction('kharbga_exchange',{p_code:current.code,p_token:current.token,p_action:action,p_row:khSelected[0],p_col:khSelected[1]});};
  const khCreate=async()=>{const name=$('nickname').value.trim();if(!name){err('Enter your nickname first.');return;}try{err('');const data=await khRpc('kharbga_create_room',{p_name:name});current={code:data.code,token:data.token,gameType:'kharbga'};localStorage.setItem('chk_session',JSON.stringify(current));await khLoad();}catch(e){err(e.message||tr('error'));}};
  const khJoin=async()=>{const name=$('nickname').value.trim(),code=$('roomcode').value.trim().toUpperCase();if(!name){err('Enter your nickname first.');return;}if(code.length!==6){err('Enter the 6-character room code.');return;}try{err('');const data=await khRpc('kharbga_join_room',{p_code:code,p_name:name});current={code:data.code,token:data.token,gameType:'kharbga'};localStorage.setItem('chk_session',JSON.stringify(current));await khLoad();}catch(e){err(e.message||tr('error'));}};
  createRoom=async()=>selectedGame==='kharbga'?khCreate():originalCreateRoom();
  joinRoom=async()=>selectedGame==='kharbga'?khJoin():originalJoinRoom();
  loadRoom=async()=>current?.gameType==='kharbga'?khLoad():originalLoadRoom();
  refreshRoom=async()=>current?.gameType==='kharbga'?khRefresh():originalRefreshRoom();
  showGame=()=>{if(current?.gameType==='kharbga')showKh();else originalShowGame();};
  showLobby=()=>{if(khChannel)sb.removeChannel(khChannel);khChannel=null;$('kharbgaGame').classList.add('hidden');originalShowLobby();};

  $('create').onclick=createRoom;$('join').onclick=joinRoom;
  const lobbyLang=$('khLobbyLang').querySelector('button');
  const setLobbyLanguage=()=>{
    if(selectedGame!=='kharbga')return;
    const ar=khLanguage==='ar';
    document.querySelector('#lobby .badge').textContent=ar?'🇹🇳 لعبة استراتيجية تونسية':'🇹🇳 TUNISIAN STRATEGY GAME';
    document.querySelector('#lobby h1').innerHTML=ar?'الخربقة.<br><em>فكّر قبل أن تتحرك.</em>':'Kharbga.<br><em>Think ahead.</em>';
    document.querySelector('#lobby p').textContent=ar?'العب الخربقة التونسية التقليدية 7×7 مع صديق عبر الإنترنت.':'Play the traditional 7×7 Tunisian strategy game with a friend online.';
    $('nickname').placeholder=ar?'اسم اللاعب':'Your nickname';$('create').textContent=ar?'إنشاء غرفة':'Create a room';$('roomcode').placeholder=ar?'أدخل رمز الغرفة':'Enter room code';$('join').textContent=ar?'الانضمام إلى غرفة':'Join a room';
    $('lobbyHint').textContent=ar?'الخربقة: لاعبان، 24 قطعة لكل لاعب.':'Kharbga supports 2 players · 24 pieces each.';
    lobbyLang.textContent=ar?'English':'العربية';
  };
  lobbyLang.onclick=()=>{khLanguage=khLanguage==='en'?'ar':'en';setLobbyLanguage();};
  document.querySelector('[data-game="kharbga"]').addEventListener('click',()=>{
    $('khLobbyLang').classList.remove('hidden');
    document.querySelector('#lobby .badge').textContent='🇹🇳 TUNISIAN STRATEGY GAME';
    document.querySelector('#lobby h1').innerHTML='Kharbga.<br><em>Think ahead.</em>';
    document.querySelector('#lobby p').textContent='Play the traditional 7×7 Tunisian strategy game with a friend online.';
    $('lobbyHint').textContent='Kharbga supports 2 players · 24 pieces each.';
    setLobbyLanguage();
  });
  document.querySelectorAll('.game-choice').forEach(btn=>{
    if(btn.dataset.game==='kharbga')return;
    btn.addEventListener('click',()=>{
      $('khLobbyLang').classList.add('hidden');
      document.querySelector('#lobby .badge').textContent=defaults.badge;
      document.querySelector('#lobby h1').innerHTML=defaults.title;
      document.querySelector('#lobby p').textContent=defaults.text;
      $('nickname').placeholder='Your nickname';$('create').textContent='Create a room';$('roomcode').placeholder='Enter room code';$('join').textContent='Join a room';
    });
  });
  const lang=document.createElement('button');lang.id='khLang';lang.className='secondary';lang.type='button';lang.textContent='العربية';$('khRoomLabel').parentElement.parentElement.appendChild(lang);
  lang.onclick=()=>{khLanguage=khLanguage==='en'?'ar':'en';khRender();};
  $('khExchange').onclick=()=>{const ex=(khView?.game_state||khView?.public||{}).exchange||{},status=ex.status||'none';khExchange(status==='requested'?'offer_first':status==='confirmed'?'offer_second':'request');};
  $('khConfirm').onclick=()=>khAction('kharbga_exchange',{p_code:current.code,p_token:current.token,p_action:'confirm'});
  $('khDecline').onclick=()=>khAction('kharbga_exchange',{p_code:current.code,p_token:current.token,p_action:'decline'});
  $('khResign').onclick=()=>{if(confirm('Resign this game?'))khAction('kharbga_resign',{p_code:current.code,p_token:current.token});};
  $('khLeave').onclick=()=>{localStorage.removeItem('chk_session');history.replaceState({},'',location.pathname);showLobby();};
  $('khBack').onclick=()=>{localStorage.removeItem('chk_session');history.replaceState({},'',location.pathname);showLobby();};
  $('khRefresh').onclick=()=>khRefresh().catch(e=>setLog(e.message));
  $('khCopy').onclick=async()=>{const url=location.origin+location.pathname+'?game=kharbga&room='+current.code;try{await navigator.clipboard.writeText('Join my Kharbga game: '+current.code+' '+url);$('khCopy').textContent=tr('copied');}catch(_){prompt('Copy this Kharbga invite:',url);}};
  window.addEventListener('load',()=>{
    const params=new URLSearchParams(location.search);
    if(params.get('game')==='kharbga'){
      selectedGame='kharbga';document.querySelector('[data-game="kharbga"]').click();
      if(params.get('room'))$('roomcode').value=params.get('room').toUpperCase();
    }
  });
})();