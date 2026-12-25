const $ = selector => document.querySelector(selector);
const keyMap = new Map();
for (const row of ['QWERTYUIOP⌫','ASDFGHJKL↵','⇧ZXCVBNM,.⇧','⌃⌥⌘ ⌘⌥←→']) {
  const line = document.createElement('div');
  for (const char of row) {
    const cap = document.createElement('span');
    cap.textContent = char;
    cap.className = char === ' ' ? 'space' : '⌥⌘T'.includes(char) ? 'hot' : '⇧↵⌫'.includes(char) ? 'mod' : '';
    line.append(cap);
    keyMap.set(char, cap);
  }
  $('#keys').append(line);
}
// The example contains both Windows and classic Mac line endings.
const promptText = 'Draw a cat, then a dog.\r\nGive them tiny hats.\rMake the hats spin.';
const lines = promptText.replace(/\r\n?/g, '\n').split('\n');
const speed = $('#speed');
const toggle = $('#toggle');
const presenter = $('#presenter');
const rewind = $('#rewind');
const state = $('#demo-state');
const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
let line = 0, pos = 0, phase = 'playing', timer, last, due, remaining = 0;
let punctuation = '';
if(reduced){
  line = lines.length-1;
  pos = lines[line].length;
  phase = 'done';
}
const labels = {playing:'Pause',paused:'Resume',waiting:'Next',rewound:'Replay',done:'Play again'};
const messages = {playing:'Live demo',paused:'Paused',waiting:'Waiting for Next',rewound:'Ready to replay',done:'Take complete'};

function draw(){
  $('#text').textContent = [...lines.slice(0,line),lines[line].slice(0,pos)].join('\n');
  toggle.setAttribute('aria-label',labels[phase]+' demo');
  $('#toggle span').textContent=labels[phase];
  $('#toggle use').setAttribute('href',phase==='playing'?'#pause':'#play');
  rewind.disabled = pos===0;
  const holding = phase==='playing' && punctuation;
  state.textContent = holding || messages[phase];
  state.classList.toggle('holding',Boolean(holding));
  $('.screen').classList.toggle('holding',Boolean(holding));
}
function stopTimer(){
  clearTimeout(timer);
  last?.classList.remove('lit');
}
function schedule(delay){
  due = performance.now()+delay;
  timer = setTimeout(step,delay);
}
function step(){
  stopTimer();
  punctuation = '';
  if(pos===lines[line].length){
    if(line===lines.length-1){phase='done';draw();return;}
    line++;pos=0;
  }
  const letter = lines[line][pos++];
  last = keyMap.get(letter.toUpperCase());
  last?.classList.add('lit');
  const end = pos===lines[line].length;
  if(end && (line===lines.length-1 || presenter.checked)){
    phase = line===lines.length-1 ? 'done' : 'waiting';
    last?.classList.remove('lit');
  } else {
    const pause=letter===',' ? 462 : letter==='.' ? 600 : 0;
    if(pause) punctuation = (letter===','?'Comma':'Period')+' · '+pause+' ms';
    schedule(pause+(74+Math.random()*55)/Number(speed.value));
  }
  draw();
}
function start(){
  stopTimer();
  phase='playing';
  step();
}
$('#reset').onclick=()=>{line=pos=0;start();};
toggle.onclick=()=>{
  if(phase==='playing'){
    remaining=Math.max(0,due-performance.now());
    stopTimer();phase='paused';draw();
  } else if(phase==='paused'){
    if(presenter.checked && pos===lines[line].length){phase='waiting';punctuation='';draw();return;}
    phase='playing';draw();schedule(remaining);
  } else {
    if(phase==='done') line=pos=0;
    start();
  }
};
rewind.onclick=()=>{
  if(!pos)return;
  stopTimer();pos=0;punctuation='';phase='rewound';draw();
};
presenter.onchange=()=>{
  if(!presenter.checked && phase==='waiting')start();
  else if(presenter.checked && phase==='playing' && pos===lines[line].length){
    stopTimer();phase='waiting';punctuation='';draw();
  }
};
speed.oninput=()=>{$('output').value=speed.value+'×';};
draw();
if(!reduced)start();
for(const button of document.querySelectorAll('.tabs button')){
  button.onclick=()=>{
    for(const tab of document.querySelectorAll('.tabs button'))tab.setAttribute('aria-pressed',String(tab===button));
    $('#full').href=$('#shot').src='screenshots/'+button.dataset.image+'.png';
    $('#shot').alt='Key Cosplay '+button.textContent+', open full size';
  };
}
