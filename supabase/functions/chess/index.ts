import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.89.0";
import { Chess } from "npm:chess.js@1.4.0";
const corsHeaders = {"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {auth:{persistSession:false,autoRefreshToken:false}});
function response(body:unknown,status=200){return new Response(JSON.stringify(body),{status,headers:{...corsHeaders,"Content-Type":"application/json"}})}
function fail(message:string,status=400){return response({error:message},status)}
async function rpc<T=any>(name:string,args:Record<string,unknown>):Promise<T>{const {data,error}=await admin.rpc(name,args);if(error)throw new Error(error.message);return data as T}
function makeToken(){const b=crypto.getRandomValues(new Uint8Array(32));return Array.from(b,x=>x.toString(16).padStart(2,"0")).join("")}
function positionKey(fen:string){const parts=fen.split(" ");const board=new Chess(fen);const epCanBeCaptured=board.moves({verbose:true}).some((m:any)=>String(m.flags).includes("e"));return [...parts.slice(0,3),epCanBeCaptured?parts[3]:"-"].join(" ")}
function repetitionCount(moves:any[],fen:string){const keys=["rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -"];for(const m of moves??[])if(m.fen)keys.push(positionKey(m.fen));return keys.filter(x=>x===positionKey(fen)).length}
function halfMoves(fen:string){return Number(fen.split(" ")[4]??0)}
function replay(moves:any[]){const chess=new Chess();for(const m of moves??[])chess.move({from:m.from,to:m.to,...(m.promotion?{promotion:m.promotion}:{})});return chess}
function buildPosition(s:any){const chess=new Chess(s.fen);const turn=s.status==="playing"&&((s.seat===1&&s.active_color==="w")||(s.seat===2&&s.active_color==="b"));return {...s,legal_moves:turn?chess.moves({verbose:true}).map((m:any)=>({from:m.from,to:m.to,promotion:m.promotion??null,san:m.san,flags:m.flags})):[]}}
async function loadState(code:string,token:string){let s:any=await rpc("chess_get_state",{p_code:code,p_token:token});if(s.clock_expired&&s.status==="playing"){const board=new Chess(s.fen);await rpc("chess_timeout",{p_code:code,p_token:token,p_expected_version:s.version,p_insufficient_material:board.isInsufficientMaterial()});s=await rpc("chess_get_state",{p_code:code,p_token:token})}return buildPosition(s)}
function canClaim(s:any){const game=replay(s.moves);return game.isThreefoldRepetition()||game.isDrawByFiftyMoves()}
Deno.serve(async(req:Request)=>{if(req.method==="OPTIONS")return new Response("ok",{headers:corsHeaders});if(req.method!=="POST")return fail("Use POST.",405);try{
 const body=await req.json(),action=String(body.action??""),code=String(body.code??"").trim().toUpperCase(),token=String(body.token??""),name=String(body.name??"").trim();
 if(action==="create"){if(!name||name.length>18)return fail("Enter a nickname (1–18 characters).");const t=makeToken(),created:any=await rpc("chess_create_room",{p_name:name,p_token:t});return response({...await loadState(created.code,t),token:t})}
 if(action==="join"){if(!/^[A-Z0-9]{6}$/.test(code))return fail("Enter a valid six-character room code.");if(!name||name.length>18)return fail("Enter a nickname (1–18 characters).");const t=makeToken();await rpc("chess_join_room",{p_code:code,p_name:name,p_token:t});return response({...await loadState(code,t),token:t})}
 if(!/^[A-Z0-9]{6}$/.test(code)||token.length<32)return fail("Your Chess room session is missing or invalid.");
 if(action==="get")return response(await loadState(code,token));
 const s:any=await loadState(code,token);if(s.status!=="playing")return response(s);
 if(action==="move"){
  if(Number(body.version)!==s.version)return fail("The board changed. Refresh before moving.",409);
  const white=s.seat===1;if((white&&s.active_color!=="w")||(!white&&s.active_color!=="b"))return fail("It is not your turn.",409);
  const chess=new Chess(s.fen),insufficient=chess.isInsufficientMaterial();let played:any;
  try{played=chess.move({from:String(body.from??""),to:String(body.to??""),...(body.promotion?{promotion:String(body.promotion)}:{})})}catch{return fail("That is not a legal chess move.")}
  if(!played)return fail("That is not a legal chess move.");
  const moveRecord={from:played.from,to:played.to,promotion:played.promotion??null,san:played.san,color:played.color,piece:played.piece,captured:played.captured??null,flags:played.flags,fen:chess.fen()};
  const history=[...(s.moves??[]),moveRecord];let finished=false,result:string|null=null;
  if(chess.isCheckmate()){finished=true;result=chess.turn()==="w"?"black":"white"}
  else if(chess.isStalemate()||chess.isInsufficientMaterial()){finished=true;result="draw"}
  else if(repetitionCount(history,chess.fen())>=5||halfMoves(chess.fen())>=150){finished=true;result="draw"}
  await rpc("chess_commit_move",{p_code:code,p_token:token,p_expected_version:s.version,p_expected_fen:s.fen,p_next_fen:chess.fen(),p_move:moveRecord,p_next_color:chess.turn(),p_finished:finished,p_result:result,p_insufficient_material:insufficient});
  return response(await loadState(code,token));
 }
 if(action==="resign"||action==="offer_draw"||action==="claim_draw"||action==="respond_draw"){
  await rpc("chess_game_action",{p_code:code,p_token:token,p_expected_version:s.version,p_action:action,p_accept:Boolean(body.accept),p_claim_valid:action==="claim_draw"&&canClaim(s)});
  return response(await loadState(code,token));
 }
 return fail("Unknown Chess action.");
}catch(e){return fail(e instanceof Error?e.message:"Unexpected Chess service error.")}});
