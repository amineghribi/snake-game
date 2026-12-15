// Rummy 13-card multiplayer client. Server RPCs validate every state transition.
let rummySelectedDiscard=null;
let rummyGroupMode=false;
let rummyGroupSelection=[];
let rummyGroups=[];
let rummyLastAction=null;

function rummyCardNode(card){
  const el=document.createElement('button');
  el.type='button';
  const grouped=rummyGroups.some(g=>g.cards.includes(card.id));
  const picked=rummyGroupSelection.includes(card.id);
  const isDiscard=card.id===rummySelectedDiscard;
  el.className='playingcard rummy-card '+(['hearts','diamonds'].includes(card.suit)?'red':'')+
    (grouped?' grouped':'')+(picked?' group-picked':'')+(isDiscard?' discard-picked':'');
  el.disabled=busy||view?.status!=='playing'||Number(view.public?.turn)!==Number(view.seat)||view.public?.phase!=='discard';
  const suit={clubs:'♣',diamonds:'♦',hearts:'♥',spades:'♠'};
  const rank=card.joker?'★':card.rank;
  const center=card.joker?'🃏':(suit[card.suit]||'★');
  el.innerHTML='<span class="rank">'+rank+'</span><span class="center">'+center+'</span><span class="corner">'+rank+'</span>';
  el.title=card.joker?'Joker':rank+' of '+card.suit;
  el.addEventListener('click',()=>{
    if(rummyGroupMode){
      if(card.id===rummySelectedDiscard||grouped)return;
      rummyGroupSelection=rummyGroupSelection.includes(card.id)?rummyGroupSelection.filter(x=>x!==card.id):[...rummyGroupSelection,card.id];
    }else{
      if(grouped)return;
      rummySelectedDiscard=rummySelectedDiscard===card.id?null:card.id;
    }
    rummyRender();
  });
  return el;
}

async function rummyLoadRoom(){
  if(!current)return;
  const seq=++viewRequest;
  const data=await rpc('rummy_get_room',{p_code:current.code,p_token:current.token});
  if(seq!==viewRequest)return;
  view=data;
  rummyLastAction=null;
  showGame();
  rummyResetBuilder();
  rummyRender();
  subscribe();
}
async function rummyRefreshRoom(){
  if(!current)return null;
  const seq=++viewRequest;
  const data=await rpc('rummy_get_room',{p_code:current.code,p_token:current.token});
  if(seq===viewRequest){view=data;rummyRender();}
  return data;
}
function rummyResetBuilder(){rummySelectedDiscard=null;rummyGroupMode=false;rummyGroupSelection=[];rummyGroups=[];}
function rummySetMessage(message,isError=false){
  const el=$('rummyLog');if(!el)return;
  el.textContent=message||'';
  el.classList.toggle('error',!!isError);
}
function rummyGroupCoverage(){
  const hand=view?.my_hand||[];
  const target=hand.filter(c=>c.id!==rummySelectedDiscard).map(c=>c.id);
  const used=rummyGroups.flatMap(g=>g.cards);
  return !!rummySelectedDiscard&&target.length===13&&used.length===13&&new Set(used).size===13&&target.every(id=>used.includes(id));
}
function rummyRender(){
  if(!view||!$('rummyGame'))return;
  const p=view.public||{};
  const players=p.players||[];
  $('rummyRoomLabel').textContent='ROOM '+view.code;
  $('rummyStatus').textContent=view.status==='waiting'?'WAITING FOR PLAYERS':view.status==='finished'?'GAME FINISHED':'RUMMY · 13 CARDS';
  $('rummyWild').textContent=p.wild_rank?'Wild joker rank: '+p.wild_rank:'';
  $('rummyTurn').textContent=view.status==='waiting'
    ? 'Waiting for '+Math.max(0,(view.max_players||p.max_players||2)-players.length)+' more player(s)'
    : view.status==='finished'?'Winner: '+(p.winner||'—')
    : Number(p.turn)===Number(view.seat)?(p.phase==='draw'?'Your turn · draw a card':'Your turn · discard a card'):'Waiting for '+(players[(Number(p.turn)||1)-1]?.name||'opponent');
  $('rummyPlayers').replaceChildren(...Array.from({length:view.max_players||p.max_players||2},(_,i)=>{
    const player=players[i],el=document.createElement('div');el.className='rummy-player'+(Number(p.turn)===i+1&&view.status==='playing'?' active':'');
    const name=document.createElement('strong');name.textContent=player?.name||'Waiting…';
    const meta=document.createElement('small');meta.textContent=player?'Player '+(i+1)+(Number(view.seat)===i+1?' · YOU':''):'Seat '+(i+1);
    el.append(name,meta);return el;
  }));
  $('rummyScores').replaceChildren(...Array.from({length:view.max_players||p.max_players||2},(_,i)=>{
    const player=players[i],el=document.createElement('div');el.className='rummy-score';
    const name=document.createElement('span');name.textContent=player?.name||'Seat '+(i+1);
    const score=document.createElement('strong');score.textContent=(p.scores||[0,0,0,0])[i]||0;
    el.append(name,score);return el;
  }));
  const discard=p.discard_top;
  $('rummyDiscardTop').replaceChildren();
  if(discard){
    const face=rummyCardNode(discard);face.disabled=true;face.classList.add('pile-card');$('rummyDiscardTop').append(face);
  }else $('rummyDiscardTop').textContent='Empty';
  $('rummyStockCount').textContent=(p.stock_count??view.deck_count??0)+' cards';
  const hand=view.my_hand||[];
  $('rummyHand').replaceChildren(...hand.map(rummyCardNode));
  $('rummyHandCount').textContent=hand.length+' cards';
  if(p.last_action&&p.last_action!==rummyLastAction){rummyLastAction=p.last_action;rummySetMessage(p.last_action);}
  const active=view.status==='playing'&&Number(p.turn)===Number(view.seat);
  const canDraw=active&&p.phase==='draw';
  const canDiscard=active&&p.phase==='discard';
  $('rummyDrawStock').disabled=busy||!canDraw;
  $('rummyDrawDiscard').disabled=busy||!canDraw||!discard;
  $('rummyDrawStock').textContent='Draw stock · '+(p.stock_count??view.deck_count??0);
  $('rummyDrawDiscard').textContent='Take discard';
  $('rummyDiscardBtn').disabled=busy||!canDiscard||!rummySelectedDiscard;
  $('rummyDeclareBtn').disabled=busy||!canDiscard||!rummyGroupCoverage();
  $('rummyModeDiscard').classList.toggle('active',!rummyGroupMode);
  $('rummyModeGroups').classList.toggle('active',rummyGroupMode);
  $('rummyGroupTools').classList.toggle('hidden',!rummyGroupMode);
  $('rummyGroupHint').textContent=rummyGroupMode
    ?'Select 3 or more ungrouped cards, then add them as a sequence or set. Exclude your discard card.'
    :'Choose one card to discard. To declare, switch to Build groups and arrange the other 13 cards.';
  $('rummyGroups').replaceChildren(...rummyGroups.map((g,i)=>{
    const row=document.createElement('div');row.className='rummy-group';
    const label=document.createElement('span');label.textContent=(g.type==='sequence'?'Sequence':'Set')+' · '+g.cards.length+' cards';
    const ids=document.createElement('small');const suitNames={clubs:'♣',diamonds:'♦',hearts:'♥',spades:'♠'};ids.textContent=g.cards.map(id=>{const card=(view.my_hand||[]).find(c=>c.id===id);return card?(card.joker?'Joker':card.rank+(suitNames[card.suit]||'')):id;}).join(' · ');
    const remove=document.createElement('button');remove.className='secondary';remove.textContent='Undo';remove.onclick=()=>{rummyGroups.splice(i,1);rummyRender();};
    row.append(label,ids,remove);return row;
  }));
  $('rummyDeclareBtn').textContent=rummyGroupCoverage()?'Declare hand':'Declare (group all 13 cards)';
  $('rummyHandTitle').textContent=canDraw?'YOUR 13 CARDS · DRAW TO START YOUR TURN':canDiscard?'YOUR HAND · '+(rummyGroupMode?'BUILDING GROUPS':'SELECT A CARD TO DISCARD'):'YOUR HAND';
  $('rummyRematch').classList.toggle('hidden',view.status!=='finished');
  $('rummyHand').classList.toggle('rummy-hand-disabled',!canDiscard);
}
async function rummyDraw(source){
  if(busy||!current)return;
  busy=true;rummyRender();
  const seq=++viewRequest;
  try{const updated=await rpc('rummy_draw',{p_code:current.code,p_token:current.token,p_source:source});if(seq===viewRequest)view=updated;rummyResetBuilder();rummyRender();rummySetMessage('Card drawn. Select one card to discard, or build a declaration.');}
  catch(e){rummySetMessage(e.message,true);}
  finally{busy=false;rummyRender();}
}
function rummyAddGroup(type){
  const ids=[...rummyGroupSelection];
  if(ids.length<3){rummySetMessage('Select at least 3 cards for a group.',true);return;}
  if(ids.some(id=>id===rummySelectedDiscard||rummyGroups.some(g=>g.cards.includes(id)))){
    rummySetMessage('A card can only belong to one group.',true);return;
  }
  rummyGroups.push({type,cards:ids});rummyGroupSelection=[];rummyRender();
  rummySetMessage((type==='sequence'?'Sequence':'Set')+' group added. Continue grouping the remaining cards.');
}
async function rummyDiscard(declareHand){
  if(busy||!current||!rummySelectedDiscard)return;
  busy=true;rummyRender();
  const seq=++viewRequest;
  try{
    const updated=await rpc('rummy_discard',{
      p_code:current.code,p_token:current.token,p_card_id:rummySelectedDiscard,
      p_declare:!!declareHand,p_groups:declareHand?rummyGroups:[]
    });
    if(seq===viewRequest)view=updated;
    rummyResetBuilder();rummyRender();
    rummySetMessage(declareHand?'Valid declaration! You won the round.':'Card discarded. The next player can draw.');
  }catch(e){rummySetMessage(e.message,true);}
  finally{busy=false;rummyRender();}
}
$('rummyDrawStock').addEventListener('click',()=>rummyDraw('stock'));
$('rummyDrawDiscard').addEventListener('click',()=>rummyDraw('discard'));
$('rummyModeDiscard').addEventListener('click',()=>{rummyGroupMode=false;rummyGroupSelection=[];rummyRender();});
$('rummyModeGroups').addEventListener('click',()=>{rummyGroupMode=true;rummyGroupSelection=[];rummyRender();});
$('rummyMakeSequence').addEventListener('click',()=>rummyAddGroup('sequence'));
$('rummyMakeSet').addEventListener('click',()=>rummyAddGroup('set'));
$('rummyUndoGroup').addEventListener('click',()=>{rummyGroups.pop();rummyRender();});
$('rummyDiscardBtn').addEventListener('click',()=>rummyDiscard(false));
$('rummyDeclareBtn').addEventListener('click',()=>rummyDiscard(true));
$('rummyRematch').addEventListener('click',()=>{localStorage.removeItem('chk_session');showLobby();});

$('rummyCopy').addEventListener('click',async()=>{
 const link=location.origin+location.pathname+'?room='+current.code+'&game=rummy';
 try{await navigator.clipboard.writeText('Join my Rummy room '+current.code+' : '+link);$('rummyCopy').textContent='Copied!';setTimeout(()=>$('rummyCopy').textContent='Copy invite',1800);}
 catch(e){prompt('Copy this Rummy invite:',link);}
});
$('rummyLeave').addEventListener('click',()=>{localStorage.removeItem('chk_session');history.replaceState({},'',location.pathname);showLobby();});
