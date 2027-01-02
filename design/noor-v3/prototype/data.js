// Sample music. Counts, years and people are examples.
const SONGS=Object.fromEntries(`kesariya|Kesariya|Pritam, Arijit Singh & Amitabh Bhattacharya|4:28|2022|Kesariya, single|Hindi
tum-hi-ho|Tum Hi Ho|Mithoon & Arijit Singh|4:22|2013|Aashiqui 2|Hindi
apna-bana-le-arijit-singh-vocals-only|Apna Bana Le|Arijit Singh, Sachin-Jigar & Amitabh Bhattacharya|4:21|2022|Bhediya|Hindi
satranga|Satranga|Shreyas Puranik, Arijit Singh & Siddharth-Garima|4:31|2023|Animal|Hindi
chaleya|Chaleya|Anirudh Ravichander, Arijit Singh & Shilpa Rao|3:20|2023|Jawan|Hindi
tujhe-kitna-chahne-lage|Tujhe Kitna Chahne Lage|Arijit Singh|4:44|2019|Kabir Singh|Hindi
agar-tum-saath-ho|Agar Tum Saath Ho|Alka Yagnik & Arijit Singh|5:41|2015|Tamasha|Hindi
raataan-lambiyan|Raataan Lambiyan|Tanishk Bagchi, Jubin Nautiyal & Asees Kaur|3:50|2021|Shershaah|Hindi
pehle-bhi-main|Pehle Bhi Main|Vishal Mishra|4:10|2023|Animal|Hindi
dil-laga-liya-maine|Dil Laga Liya Maine|Alka Yagnik & Udit Narayan|5:32|2002|Dil Hai Tumhaara|Hindi
lahore|Lahore|Guru Randhawa|3:18|2017|Lahore, single|Punjabi
excuses|Excuses|AP Dhillon, Gurinder Gill & Intense|2:56|2020|Excuses, single|Punjabi
brown-munde|Brown Munde|AP Dhillon, Gurinder Gill & Shinda Kahlon|4:26|2020|Brown Munde, single|Punjabi
high-rated-gabru|High Rated Gabru|Guru Randhawa|3:24|2017|High Rated Gabru, single|Punjabi
softly|Softly|Karan Aujla & Ikky|2:35|2023|Making Memories|Punjabi
born-to-shine|Born to Shine|Diljit Dosanjh|3:33|2020|G.O.A.T.|Punjabi
night-changes|Night Changes|One Direction|3:46|2014|Four|English
blinding-lights|Blinding Lights|The Weeknd|3:20|2020|After Hours|English
perfect|Perfect|Ed Sheeran|4:23|2017|Divide|English
shape-of-you|Shape of You|Ed Sheeran|3:53|2017|Divide|English`.split('\n').map(l=>{const [id,t,a,d,y,al,g]=l.split('|'),[m,s]=d.split(':');return [id,{id,t,a,y,al,g,d:+m*60+ +s,im:'im/s-'+id+'.jpg'}]}));
const APNA='apna-bana-le-arijit-singh-vocals-only',TK='tujhe-kitna-chahne-lage';
const SINGERS=[['arijit-singh','Arijit Singh'],['shreya-ghoshal','Shreya Ghoshal'],['karan-aujla','Karan Aujla'],['diljit-dosanjh','Diljit Dosanjh'],['ap-dhillon','AP Dhillon'],['atif-aslam','Atif Aslam'],['shubh','Shubh'],['ed-sheeran','Ed Sheeran'],['jubin-nautiyal','Jubin Nautiyal'],['guru-randhawa','Guru Randhawa'],['the-weeknd','The Weeknd']].map(([id,n])=>({id,n,im:id==='the-weeknd'?'im/s-blinding-lights.jpg':id==='guru-randhawa'?'im/a-guru-randhawa-g.jpg':`im/a-${id}.jpg`}));
const ALBUMS=[
 {id:'best',n:'Best of Arijit Singh',y:'2016',im:'im/al-best-of-arijit-singh.jpg',lg:'im/al-best-of-arijit-singh-560.jpg',s:['tum-hi-ho','agar-tum-saath-ho',TK,APNA,'satranga','kesariya']},
 {id:'sad',n:'Sad Love Songs',y:'2024',im:'im/al-arijit-singh-sad-love-songs.jpg',s:['agar-tum-saath-ho','tum-hi-ho',TK]},
 {id:'chaleya',n:'Chaleya',y:'Single, 2023',im:'im/al-chaleya-single.jpg',s:['chaleya']},
 {id:'gehra',n:'Gehra Hua',y:'Single, 2025',im:'im/al-gehra-hua-single.jpg',s:['satranga','kesariya']},
 {id:'divide',n:'Divide',y:'2017',im:'im/s-perfect.jpg',s:['perfect','shape-of-you']},
 {id:'goat',n:'G.O.A.T.',y:'2020',im:'im/s-born-to-shine.jpg',s:['born-to-shine']}];
const PLAYLISTS=[
 {id:'bollywood',n:'Bollywood',c:'kesariya',s:['kesariya','satranga','chaleya','raataan-lambiyan','pehle-bhi-main','dil-laga-liya-maine']},
 {id:'english',n:'English',c:'perfect',s:['perfect','shape-of-you','blinding-lights','night-changes']},
 {id:'road-trip',n:'Road Trip',c:'lahore',s:['lahore','excuses','brown-munde','high-rated-gabru','softly','born-to-shine']},
 {id:'late-night',n:'Late Night',c:'agar-tum-saath-ho',s:['agar-tum-saath-ho','tum-hi-ho',TK]}];
// One message a day. *stars* are bold. "why" says what the analyser looked at.
const DAYS=[
 {m:'Songs that match *your taste*',why:'From your last two weeks of listening',s:['pehle-bhi-main','raataan-lambiyan','excuses','lahore','night-changes','blinding-lights','softly']},
 {m:'*New arrivals* from singers you play',why:'You play Karan Aujla and AP Dhillon most days',s:['softly','excuses','born-to-shine','brown-munde','high-rated-gabru','lahore','satranga']},
 {m:'Because you played *Satranga* a lot',why:'9 times this week',s:['pehle-bhi-main','kesariya',APNA,'chaleya',TK,'tum-hi-ho','raataan-lambiyan']},
 {m:'You have *not heard* these in a while',why:'You played them a lot last month',s:['dil-laga-liya-maine','agar-tum-saath-ho','perfect','night-changes','lahore','tum-hi-ho','high-rated-gabru']},
 {m:'More of *Arijit Singh* for you',why:'Your most played singer this month',s:['kesariya','tum-hi-ho',APNA,'chaleya','satranga','agar-tum-saath-ho',TK]},
 {m:'What you play *late at night*',why:'From songs you played after 10 pm',s:['agar-tum-saath-ho',TK,'perfect','tum-hi-ho','night-changes','raataan-lambiyan','pehle-bhi-main']},
 {m:'*Road Trip* is what you play lately',why:'14 of your last 30 songs are in it',s:['brown-munde','excuses','softly','lahore','born-to-shine','high-rated-gabru','satranga']}];
const GENERIC={m:'*Liked songs* to play again',why:'Suggestions are off in Settings',s:['kesariya','pehle-bhi-main','perfect','raataan-lambiyan','tum-hi-ho','excuses','chaleya']};
const PICKED={m:'*Start* with singers you picked',why:'Play a few songs and this gets closer to you',s:['kesariya','tum-hi-ho','raataan-lambiyan','excuses','softly','chaleya','born-to-shine']};
const LOCAL=['born-to-shine','excuses','brown-munde','high-rated-gabru','lahore','softly','kesariya','tum-hi-ho'];
// The app's own presets (lib/services/equalizer_settings.dart)
const EQS={Flat:[0,0,0,0,0],'Bass Boost':[5,3,0,0,0],Vocal:[-2,-1,3,4,1],Bollywood:[3,1,0,2,2],Pop:[-1,2,3,2,-1],Rock:[4,2,-1,2,4],Electronic:[5,2,0,2,4],Acoustic:[2,1,2,2,3],Classical:[3,1,-1,1,3],'Late Night':[-3,0,2,1,-2]};
const LABELS={kesariya:'Sony Music India'},UNOFFICIAL=[APNA,'satranga','chaleya'];
