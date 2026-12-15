/* Dots and Boxes client adapter. Uses the platform's shared room/session lifecycle. */
(() => {
  const originalCreateRoom=createRoom, originalJoinRoom=joinRoom;
  const originalLoadRoom=loadRoom, originalRefreshRoom=refreshRoom;
  const originalShowGame=showGame, originalShowLobby=showLobby;
  let dotsView=null, dotsChannel=null, dotsBusy=false, dotsLanguage='en';

  const copy={
    en:{waiting:'WAITING FOR PLAYERS',playing:'DOTS AND BOXES · LIVE',finished:'MATCH FINISHED',turn:'YOUR TURN',wait:'Waiting for another player…',move:'Tap an empty edge to draw a line.',score:'Boxes',copy:'Copy invite',leave:'Leave',refresh:'Refresh',back:'Back to games',copied:'Copied!',error:'Move failed. Refresh and try again.',win:'Winner',tie:'Draw',players:'Players',room:'ROOM ',last:'Last move',language:'العربية'},
    fr:{waiting:'EN ATTENTE DES JOUEURS',playing:'POINTS ET CARRÉS · EN DIRECT',finished:'PARTIE TERMINÉE',turn:'À VOUS DE JOUER',wait:'En attente des autres joueurs…',move:'Touchez un côté libre pour tracer une ligne.',score:'Cases',copy:'Copier le lien',leave:'Quitter',refresh:'Actualiser',back:'Retour aux jeux',copied:'Copié !',error:'Coup impossible. Actualisez et réessayez.',win:'Gagnant',tie:'Égalité',players:'Joueurs',room:'SALLE ',last:'Dernier coup',language:'العربية'},
    ar:{waiting:'في انتظار اللاعبين',playing:'النقاط والمربعات · مباراة مباشرة',finished:'انتهت المباراة',turn:'دورك الآن',wait:'في انتظار بقية اللاعبين…',move:'اضغط على ضلع فارغ لرسم خط.',score:'المربعات',copy:'نسخ رابط الدعوة',leave:'مغادرة',refresh:'تحديث',back:'العودة إلى الألعاب',copied:'تم النسخ!',error:'تعذر تنفيذ الحركة. حدّث اللعبة وحاول مجدداً.',win:'الفائز',tie:'تعادل',players:'اللاعبون',room:'الغرفة ',last:'آخر حركة',language:'Français'}
  };
  const tr=k=>copy[dotsLanguage][k]||copy.en[k]||k;
  const $dots=id=>document.getElementById(id);
  const dotsRpc=(name,args)=>rpc(name,args);

  function dotsShowGame(){
    $('lobby').classList.add('hidden');
    ['game','rummyGame','kharbgaGame','chessGame'].forEach(id=>$(id).classList.add('hidden'));
    $('dotsGame').classList.remove('hidden');
  }
  function dotsShowLobby(){
    if(dotsChannel)sb.removeChannel(dotsChannel);
    dotsChannel=null;dotsView=null;dotsBusy=false;
    $('dotsGame').classList.add('hidden');
    originalShowLobby();
  }
  function dotsSetMessage(message,isError=false){
    const el=$dots('dotsNotice');if(!el)return;
    el.textContent=message;el.classList.toggle('error',!!isError);
  }
  async function dotsLoad(){
    if(!current)return;
    const seq=++viewRequest;
    const data=await dotsRpc('dots_get_room',{p_code:current.code,p_token:current.token});
    if(seq!==viewRequest)return;
    dotsView=data;dotsShowGame();dotsRender();dotsSubscribe();
  }
  async function dotsRefresh(){
    if(!current)return null;
    const seq=++viewRequest;
    const data=await dotsRpc('dots_get_room',{p_code:current.code,p_token:current.token});
    if(seq===viewRequest){dotsView=data;dotsRender();}
    return data;
  }
  function dotsSubscribe(){
    if(dotsChannel)sb.removeChannel(dotsChannel);
    dotsChannel=sb.channel('dots-'+current.code)
      .on('postgres_changes',{event:'UPDATE',schema:'public',table:'chk_rooms',filter:'code=eq.'+current.code},async payload=>{
        if(payload.new?.code===current.code){try{await dotsRefresh();}catch(e){dotsSetMessage(e.message,true);}}
      }).subscribe();
  }
  async function dotsCreate(){
    const name=$('nickname').value.trim();
    if(!name){err('Enter your nickname first.');return;}
    try{
      err('');
      const data=await dotsRpc('dots_create_room',{p_name:name,p_max_players:Number($('dotsMaxPlayers').value)});
      current={code:data.code,token:data.token,gameType:'dots'};
      localStorage.setItem('chk_session',JSON.stringify(current));
      await dotsLoad();
    }catch(e){err(e.message||tr('error'));}
  }
  async function dotsJoin(){
    const name=$('nickname').value.trim(),code=$('roomcode').value.trim().toUpperCase();
    if(!name){err('Enter your nickname first.');return;}
    if(code.length!==6){err('Enter the 6-character room code.');return;}
    try{
      err('');
      const data=await dotsRpc('dots_join_room',{p_code:code,p_name:name});
      current={code:data.code,token:data.token,gameType:'dots'};
      localStorage.setItem('chk_session',JSON.stringify(current));
      await dotsLoad();
    }catch(e){err(e.message||tr('error'));}
  }
  async function dotsMove(orientation,row,col){
    if(dotsBusy||!dotsView||dotsView.status!=='playing')return;
    dotsBusy=true;dotsRender();
    try{
      const data=await dotsRpc('dots_move',{
        p_code:current.code,p_token:current.token,
        p_expected_version:Number(dotsView.public?.version||0),
        p_orientation:orientation,p_row:row,p_col:col
      });
      dotsView=data;dotsRender();
    }catch(e){dotsSetMessage(e.message||tr('error'),true);}
    finally{dotsBusy=false;dotsRender();}
  }
  function dotsBoard(){
    const p=dotsView.public||{},size=Number(p.board_size||4),edges=p.edges||{},boxes=p.boxes||[];
    const colors=['#e9c878','#76c7ff','#ff8b8b','#9be39c'];
    const board=$dots('dotsBoard');
    board.style.gridTemplateColumns='repeat('+(size*2+1)+', minmax(0,1fr))';
    board.replaceChildren();
    for(let y=0;y<=size*2;y++){
      for(let x=0;x<=size*2;x++){
        const el=document.createElement((x%2===0&&y%2===0)?'span':(x%2===1&&y%2===1)?'div':'button');
        if(x%2===0&&y%2===0){el.className='dots-point';el.setAttribute('aria-hidden','true');}
        else if(x%2===1&&y%2===1){
          const owner=boxes[(Math.floor(y/2)*size)+Math.floor(x/2)];
          el.className='dots-box';
          if(owner!==null&&owner!==undefined)el.style.background=colors[(Number(owner)-1)%4]+'35';
          if(owner!==null&&owner!==undefined){el.textContent=String(owner);el.style.color=colors[(Number(owner)-1)%4];}
        }else{
          const horizontal=y%2===0;
          const row=horizontal?y/2:(y-1)/2;
          const col=horizontal?(x-1)/2:x/2;
          const key=(horizontal?'h:':'v:')+row+':'+col;
          const filled=edges[key]===true;
          el.type='button';
          el.className='dots-edge '+(horizontal?'horizontal':'vertical')+(filled?' filled':'');
          el.disabled=filled||dotsBusy||dotsView.status!=='playing'||Number(p.turn)!==Number(dotsView.seat);
          if(filled){el.style.background=colors[(Number((p.edge_owners||{})[key]||p.last_move?.seat||1)-1)%4];}
          el.setAttribute('aria-label',(horizontal?'Horizontal':'Vertical')+' edge '+row+','+col);
          el.addEventListener('click',()=>dotsMove(horizontal?'h':'v',row,col));
        }
        board.append(el);
      }
    }
  }
  function dotsRender(){
    if(!dotsView)return;
    const p=dotsView.public||{},players=p.players||[],scores=p.scores||[];
    const seat=Number(dotsView.seat),turn=Number(p.turn||1);
    const status=dotsView.status;
    $dots('dotsRoomLabel').textContent=tr('room')+dotsView.code;
    $dots('dotsStatus').textContent=status==='waiting'?tr('waiting'):status==='finished'?tr('finished'):tr('playing');
    $dots('dotsPlayers').replaceChildren(...Array.from({length:Number(p.player_count||dotsView.max_players||2)},(_,i)=>{
      const player=players[i],el=document.createElement('div');
      el.className='dots-player'+(turn===i+1&&status==='playing'?' active':'');
      const name=document.createElement('strong');name.textContent=player?.name||('Seat '+(i+1));
      const score=document.createElement('small');score.textContent=tr('score')+': '+(scores[i]||0)+(seat===i+1?' · YOU':'');
      el.append(name,score);return el;
    }));
    const winners=p.winner_seats||[];
    if(status==='finished')dotsSetMessage(winners.length>1?tr('tie'):tr('win')+': '+(players[winners[0]-1]?.name||'Player '+winners[0]));
    else if(status==='waiting')dotsSetMessage(tr('wait'));
    else if(turn===seat)dotsSetMessage(tr('turn')+' — '+tr('move'));
    else dotsSetMessage((players[turn-1]?.name||'Player '+turn)+' is playing…');
    dotsBoard();
    $dots('dotsRefresh').textContent=tr('refresh');
    $dots('dotsCopy').textContent=tr('copy');
    $dots('dotsLeave').textContent=tr('leave');
    $dots('dotsBack').textContent=tr('back');
    $dots('dotsLanguage').textContent=tr('language');
    $dots('dotsBack').classList.toggle('hidden',status!=='finished');
  }

  createRoom=async()=>selectedGame==='dots'?dotsCreate():originalCreateRoom();
  joinRoom=async()=>selectedGame==='dots'?dotsJoin():originalJoinRoom();
  loadRoom=async()=>current?.gameType==='dots'?dotsLoad():originalLoadRoom();
  refreshRoom=async()=>current?.gameType==='dots'?dotsRefresh():originalRefreshRoom();
  showGame=()=>current?.gameType==='dots'?dotsShowGame():originalShowGame();
  showLobby=()=>{if(current?.gameType==='dots'||dotsChannel)dotsShowLobby();else originalShowLobby();};

  $('create').onclick=createRoom;$('join').onclick=joinRoom;
  $('dotsCopy').onclick=async()=>{
    const link=location.origin+location.pathname+'?game=dots&room='+current.code;
    try{await navigator.clipboard.writeText('Join my Dots and Boxes room '+current.code+' : '+link);$('dotsCopy').textContent=tr('copied');}
    catch(_){prompt('Copy this Dots and Boxes invitation:',link);}
  };
  $('dotsLeave').onclick=()=>{localStorage.removeItem('chk_session');history.replaceState({},'',location.pathname);showLobby();};
  $('dotsBack').onclick=()=>{localStorage.removeItem('chk_session');history.replaceState({},'',location.pathname);showLobby();};
  $('dotsRefresh').onclick=()=>dotsRefresh().catch(e=>dotsSetMessage(e.message,true));
  $('dotsLanguage').onclick=()=>{dotsLanguage=dotsLanguage==='en'?'fr':dotsLanguage==='fr'?'ar':'en';$('dotsGame').dir=dotsLanguage==='ar'?'rtl':'ltr';dotsRender();};
  document.querySelector('[data-game="dots"]').addEventListener('click',()=>{
    $('dotsOptions').classList.remove('hidden');
    $('lobbyHint').textContent='Dots and Boxes supports 2–4 players. Complete boxes to score; completing a box gives you another turn.';
  });
  document.querySelectorAll('.game-choice').forEach(btn=>{
    if(btn.dataset.game==='dots')return;
    btn.addEventListener('click',()=>$('dotsOptions').classList.add('hidden'));
  });
  window.addEventListener('load',()=>{
    const params=new URLSearchParams(location.search);
    if(params.get('game')==='dots'){
      selectedGame='dots';document.querySelector('[data-game="dots"]').click();
      if(params.get('room'))$('roomcode').value=params.get('room').toUpperCase();
    }
  });
})();