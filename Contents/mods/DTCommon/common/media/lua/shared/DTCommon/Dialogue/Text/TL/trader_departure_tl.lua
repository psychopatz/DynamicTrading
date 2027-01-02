-- Tagalog (TL) overlay for DynamicTrading trader_departure Dialogue pools.
-- Loaded only when active language is TL. Pure ASCII.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.RegisterOverlay("TL", {
    dt_dep_wind_friend = {
        "Nagsisimula na akong magkwenta, kaibigan - may oras pa kung gusto mong makipagpalitan.",
        "Hihigpitan na namin ang mga bag maya-maya, kaya tingnan mo na habang bukas pa.",
    },
    dt_dep_wind_pos = {
        "Tinitingnan na ang imbentaryo bago mag-ligpit - marami pang oras makipag-trade.",
        "Hindi kami magtatagal dito buong araw, pero bukas pa ang mga bag para sa iyo.",
    },
    dt_dep_wind_neg = {
        "Isasara ko na ang listahan maya-maya - bumili ka na o umalis.",
        "Hindi kami nakaparada rito buong araw. Isasara na ang bag maya-maya.",
    },
    dt_dep_wind_default = {
        "Inaayos na ang mga kahon para sa biyahe - bukas pa ang tindahan nang kaunti.",
        "Binibilang ang natitira sa bag bago kami bumalik sa highway.",
    },
    dt_dep_pack_friend = {
        "Huling tawag na, kaibigan - isinasara na ang mga bag at aalis na rin maya-maya.",
        "Tinatalian na ang karga - kunin mo na ang kailangan mo bago kami bumiyahe.",
    },
    dt_dep_pack_pos = {
        "Halos nakaimpake na - magsabi ka na agad kung may gusto ka pang palitan.",
        "Isinasara na ang mga kahon ng suplay - lalakad na kami sa ilang minuto.",
    },
    dt_dep_pack_neg = {
        "Isinasara na ang mga bag ngayon. Huling pagkakataon bumili o umalis.",
        "Tinatali na ang karga - aalis na kami sa ilang minuto.",
    },
    dt_dep_pack_default = {
        "Tinatalian na ang mga bag - babalik na kami sa highway maya-maya.",
        "Huling tawag sa counter bago umalis ang caravan na ito.",
    },
    dt_dep_roll_friend = {
        "Ayos na ang mga bag at tinatawag na kami ng daan - salamat sa maayos na palitan, kaibigan.",
        "Aalis na ang caravan ngayon. Panatilihing may karga ang radyo at mag-ingat.",
    },
    dt_dep_roll_pos = {
        "Tutuloy na sa susunod na bayan - abangan kami sa highway band kapag kailangan mo ng gamit.",
        "Oras na namin - bibiyahe bago dumilim. Magandang palitan sa iyo.",
    },
    dt_dep_roll_neg = {
        "Sarado na ang tindahan. Aalis na ang caravan.",
        "Nakakandado na ang mga bag - tutulak na kami sa daan.",
    },
    dt_dep_roll_default = {
        "Oras na para tumuloy sa susunod na settlement - aalis na ang caravan.",
        "Ligtas na ang karga, balik sa kalsada - kita ulit sa susunod na ikot.",
    },
    dt_dep_ask_dest_friend = {
        "Bukas pa ang mga bag ng {slot.time_phrase}, kaibigan - pagkatapos tutulak na papuntang {slot.destination}.",
        "Mananatili pa ng {slot.time_phrase} bago dalhin ang kargang ito sa {slot.destination}.",
    },
    dt_dep_ask_dest_pos = {
        "May mga {slot.time_phrase} pa bago kami mag-impake papuntang {slot.destination}.",
        "Balak naming umalis sa loob ng {slot.time_phrase} - susunod na hinto ay {slot.destination}.",
    },
    dt_dep_ask_dest_neu = {
        "Nakaparada pa kami ng {slot.time_phrase}, tapos tutuloy sa {slot.destination}.",
        "Bukas ang mga bag ng {slot.time_phrase} bago kami lumipat sa {slot.destination}.",
    },
    dt_dep_ask_neg = {
        "Aalis kami sa loob ng {slot.time_phrase}. Hindi para sa iyo ang ruta ko.",
        "Mga {slot.time_phrase} pa - at hindi ko sinasabi ang susunod kong hinto sa hindi ko pinagkakatiwalaan.",
    },
    dt_dep_ask_resident = {
        "Permanente ang trading post ko rito - hindi ako naglalakbay.",
        "Naka-puwesto na ang counter ko rito sa bayan.",
    },
    dt_dep_ask_time = {
        "Bukas pa ang mga bag ng {slot.time_phrase} bago kami bumalik sa highway.",
        "May {slot.time_phrase} pa kami sa hintong ito bago umalis.",
    },
    dt_dep_ask_default = {
        "Bukas ang mga bag ngayon - magtatagal pa nang kaunti bago tumuloy sa daan.",
        "Tumatambay lang hanggang makapag-benta ng gamit, tapos balik kalsada.",
    },
    dt_dep_ext_ok_friend = {
        "Para sa mabuting suki? Sige - paghihintayin ko pa ang caravan ng isang oras.",
        "Sige, kaibigan, iiwan ko munang bukas ang mga bag nang mas matagal para sa iyo.",
    },
    dt_dep_ext_ok_pos = {
        "Sige - puwede akong magpahuli ng isang oras kung may kalakal ka.",
        "Ayos lang - mananatili pa kami rito nang kaunti bago lumakad.",
    },
    dt_dep_ext_ok_neg = {
        "Isang dagdag na oras lang, wala nang iba. Sulitin mo ang paghihintay.",
        "Sige - bubuksan ko pa nang kaunti ang bag, isang beses lang.",
    },
    dt_dep_ext_ok_default = {
        "Kopya - mabibigyan kita ng dagdag na isang oras bago umalis ang caravan.",
        "Sige, maghihintay pa kami nang kaunti - huwag kaming paasahin sa wala.",
    },
    dt_dep_ext_no_friend = {
        "Pasensya na, kaibigan - sagad na talaga ang oras ng ruta ko.",
        "May isa pang settlement na naghihintay ng karga bago dumilim - hindi na puwedeng maantala.",
    },
    dt_dep_ext_no_pos = {
        "Hindi na mapipigilan ang caravan - kailangang umabot sa susunod na bayan bago mag-takipsilim.",
        "Naiurong na namin ang alis minsan - malayo pa ang lalakarin namin.",
    },
    dt_dep_ext_no_neg = {
        "Hindi sumusunod sa orasan mo ang caravan ko. Aalis kami sa oras.",
        "Hindi na ako magsasayang ng liwanag kakahintay sa iyo.",
    },
    dt_dep_ext_no_default = {
        "Hindi na puwedeng iurong ang iskedyul - kailangang gumalaw ang karga.",
        "Wala nang antala - nag-iimpake na kami at aalis sa oras.",
    },
    dt_dep_bad_friend = {
        "Hindi ko inakalang magsasalita ka nang ganyan sa akin. Isinasara na ang bag - aalis na kami!",
        "Sarado na ang tindahan at tapos na ang usapan. Crew, mag-impake na - aalis na tayo!",
    },
    dt_dep_bad_pos = {
        "Sobra na iyon - isinasara ko na ang ledger at aalis na.",
        "Hindi ko kailangan ang pera mo para tiisin iyan. Aalis na ang caravan.",
    },
    dt_dep_bad_neg = {
        "Isara ang mga bag! Crew, handa na - tapos na tayo sa taong ito!",
        "Tapos na ang palitan at ang hintong ito. Aalis na bago pa uminit ang ulo ko!",
    },
    dt_dep_bad_default = {
        "Sarado na ang ledger - kunin ang mga kahon, crew, aalis na tayo rito!",
        "Sawa na ako rito. Nakatali na ang mga bag at aalis na ang caravan!",
    },
    dt_dep_open_friend = {
        "Naabutan mo akong nagsasara na ng huling strap, kaibigan - mabilisang palitan bago kami umalis?",
        "Paalis na sana kami sa highway, pero may isang minuto pa ako para sa iyo.",
    },
    dt_dep_open_pos = {
        "Sakto ang dating mo - halos nakasara na ang mga bag. Ano ang bibilhin mo?",
        "Aalis na kami sa ilang minuto - bilisan mo kung gusto mong tumingin ng paninda.",
    },
    dt_dep_open_neg = {
        "Halos nakatali na ang mga bag at paalis na ako. Bilisan mo.",
        "Paalis na talaga kami - bumili ka na agad o tumabi ka.",
    },
    dt_dep_open_default = {
        "Malapit na naming itali ang mga bag at umalis - ano ang kailangan mo?",
        "Naabutan mo kami bago umalis - may mabilis na minuto pa bago bumiyahe.",
    },
    dt_rv_dep_friend = {
        "Uy kaibigan, abiso lang sa radyo - nagtatali na kami ng mga bag kung papunta ka pa.",
        "Naghihintay pa kami sa lokasyon mo, kaibigan, pero paalis na rin kami kung abala ka.",
    },
    dt_rv_dep_pos = {
        "Radio check - nagsisimula na kaming mag-impake sa tagpuan. Papunta ka pa ba?",
        "Paubos na ang oras namin sa pin mo - sabihin mo kung parating ka na.",
    },
    dt_rv_dep_neg = {
        "Huling tawag sa linyang ito - isasabit na namin ang mga bag sa ilang minuto at aalis na.",
        "Hindi na kami magtatagal sa labas. Magsalita ka na o aalis na kami.",
    },
    dt_rv_dep_default = {
        "Abiso sa radyo - malapit na kaming mag-impake sa tagpuan. Papunta ka pa ba?",
        "Patapos na ang paghihintay namin sa lokasyon mo - sumagot ka kung kailangan pa naming maghintay.",
    },
    dt_rv_dep_omw_friend = {
        "Kopya, kaibigan - bilisan mo rito, iiwan ko pang bukas ang isang bag para sa iyo.",
        "Ayos - bukas lang ang radyo habang papunta ka.",
    },
    dt_rv_dep_omw_neg = {
        "Bilisan mo na - halos nakatali na ang mga bag.",
        "Dalian mo. Hindi na kami magtatagal dito sa labas.",
    },
    dt_rv_dep_omw_default = {
        "Kopya - bilisan mo na, halos nakatali na ang mga bag.",
        "Ayos - bukas ang linya habang papunta ka rito.",
    },
})

return Dialogue
