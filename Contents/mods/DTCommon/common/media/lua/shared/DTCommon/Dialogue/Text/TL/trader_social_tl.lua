-- Tagalog (TL) overlay pack for DynamicTrading social Dialogue packs.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.RegisterOverlay("TL", {
    dt_open_trader_default = {
        "Magpapalitan ka ba, o dumadaan lang?",
        "May paninda ako kung may maayos kang kapalit.",
    },
    dt_open_trader_warm_ip = {
        "Buti nagkita ulit tayo. Gusto mo bang silipin ang dala ko?",
    },
    dt_open_trader_radio_default = {
        "Kopya, malinaw ka. Magte-trade ka ba?",
    },
    dt_open_guard_default = {
        "Nagbabantay lang ako. Gusto mong kausapin ang mangangalakal?",
    },
    dt_intro_trader_neutral = {
        "Sige {player}, ako si {npc}. Mabuting malaman kung sino ang kausap ko.",
    },
    ftrad_lead_neu = {
        "Kasama ako sa {spoken}. Nagdadala kami ng paninda sa mga daan.",
    },
    ftrad_repeat = {
        "Nasa {short} pa rin ako.",
    },
    dt_fw_trader_default = {
        "Ingat sa biyahe. Tawagin mo lang kami kung kailangan mo ng gamit.",
    },
    dt_open_trader_radio_weak = {
        "Kopya... *kssht*... sino ang nasa linyang ito?",
    },
    dt_trade_default = {
        "Sige, tingnan mo ang mga dala ko.",
    },
    dt_trade_radio_default = {
        "Hindi makapagpalitan sa radyo. Gusto mo bang puntahan kita?",
    },
    dt_watch_default = {
        "Tahimik pa naman dito. Mag-ingat ka lang sa labas.",
    },
    dt_occ_trader_live = {
        "Ako ang mangangalakal - ako ang bahala sa bilihan at palitan.",
    },
    dt_occ_guard_live = {
        "Bantay lang ako rito para walang magtangkang gumawa ng gulo.",
    },
    dt_rumor_quiet = {
        "Matatag pa naman ang presyo sa ngayon.",
    },
    dt_news_default = {
        "Balita sa daan {slot.gossip_time}, may {slot.gossip_summary} daw sa malapit.",
    },
    dt_squad_greet_trader = {
        "Tuloy. Piliin mo kung sino ang gusto mong kausapin.",
    },
    dt_insult_live = {
        "Kapag nagpatuloy ka nang ganyan, dodoblehin ko ang presyo.",
    },
    dt_ops_settlement_camp = {
        "Palitan muna ng gamit ang lakad dito - malaking tulong ang pagkain, tubig, at gamot.",
    },
    dt_ops_settlement_post = {
        "Maayos na ang takbo ng palitan dito. Tuloy-tuloy lang ang dating ng mga suplay.",
    },
    dt_ops_settlement_hub = {
        "Malaki na ang galawan ng kalakal dito - laging may dumadaang karaban.",
    },
    dt_ops_caravan_large_crew = {
        "Maganda ang takbo ng biyahe - may mga dagdag akong kasama para magbuhat at magbantay.",
    },
    dt_ops_caravan_growing_crew = {
        "Unti-unting lumalago. May dagdag nang kasama sa pagbuhat ng paninda.",
    },
    dt_ops_caravan_equipped_solo = {
        "Mag-isa pa rin ako, pero malaking tulong ang mga bag na ipinagpalit mo.",
    },
    dt_ops_caravan_needs_pack = {
        "Kung ano lang ang kaya kong buhatin sa ngayon. Kung may matibay kang bag, bibilhin ko iyan.",
    },
    dt_ops_caravan_needs_cooler = {
        "Ayos na ang mga bag ko, cooler na lang ang kulang para makapagdala ng sariwang pagkain.",
    },
    dt_ops_default = {
        "Tuloy-tuloy lang ang ikot ng paninda sa daan.",
    },
    dt_ex_player_buy = {
        "Kukunin ko ang {trade.buy_summary} - heto ang ${trade.net_abs}.",
    },
    dt_ex_player_sell = {
        "May dala akong {trade.sell_summary} kung bumibili ka.",
    },
    dt_ex_player_barter_even = {
        "Palit na lang tayo ng {trade.sell_summary} para sa {trade.buy_summary}?",
    },
    dt_ex_trader_buy_ok = {
        "Sa iyo na iyan. Salamat sa maayos na usapan.",
    },
    dt_ex_trader_sell_ok = {
        "Kaya kong ibenta iyan - heto ang ${trade.net_abs}.",
    },
    dt_ex_trader_bag_equipped = {
        "Matibay itong bag - isusuot ko na agad para mas marami akong mabuhat.",
    },
    dt_ex_trader_cooler = {
        "May maayos na cooler na rin - makakapagdala na ako ng sariwang pagkain.",
    },
    dt_ref_player_no_cash = {
        "Kulang ang pera mo ng ${trade.shortfall} - magdagdag ka ng item para makipagpalitan.",
    },
    dt_ref_trader_no_cash = {
        "May ${trade.trader_cash} lang ako ngayon - pumili ka ng kapalit sa paninda ko o palagpasin muna ang kulang.",
    },
    dt_ref_trader_overweight = {
        "Puno na ang bag ko - bumili ka muna o magbenta ng mas malaking bag.",
    },
    dt_ref_overstocked = {
        "Marami na akong ganyan ngayon - hindi na kasya sa dala ko.",
    },
    dt_ref_suggest_specialist = {
        "Hindi ko linya iyan - subukan mo sa {trade.suggested_specialist}.",
    },
    dt_ref_hostile_cutoff = {
        "Sarado na ang kalakalan para sa iyo. Humingi ka muna ng tawad o magpakita ng kabutihan.",
    },
    dt_ref_rotten_disgust = {
        "Kadiri - ilayo mo yang bulok sa mesa ko bago bumaho lahat ng paninda ko!",
    },
    dt_act_insult_fed_up = {
        "Tama na - sarado na ang bag ko para sa iyo hanggang hindi ka humihingi ng tawad.",
    },
    dt_act_apology_calm = {
        "Sige, tanggap ko na. Panatilihin nating maayos ang usapan.",
    },
    dt_act_flirt_reciprocated = {
        "Aba - pinakamagandang alok na narinig ko ngayong linggo, at hindi pa nga bukas ang bag ko.",
    },
    dt_act_comfort_grateful = {
        "Salamat sa sinabi mo... nakakapagod din talaga ang mahabang biyahe.",
    },
    dt_act_joke_happy = {
        "Haha! Kailangan ko yan - nakakalungkot dumaan sa mga patay na bayan.",
    },
    dt_dem_fav_grateful = {
        "Hindi ko pa nakakalimutan ang tulong mo - bibigyan kita ng pinakamagandang presyo ngayon.",
    },
    dt_dem_fav_flirty = {
        "Uy - paborito kong mukha sa buong ruta. Tingnan mo kung ano ang itinabi ko para sa'yo.",
    },
    dt_gift_bag_upgrade = {
        "Ibinibigay mo sa akin itong bag? Maraming salamat - isusuot ko na agad!",
    },
    dt_gift_rotten_backfire = {
        "Bulok na basura ang ibinibigay mo? Huwag mo akong insultuhin!",
    },
    dt_ex_trader_buy_grateful = {
        "Sa'yo na lahat - masaya akong matulungan ka pagkatapos ng kabaitan mo sa akin.",
    },
    dt_ops_grateful = {
        "Mas maayos ang lakad ko ngayon dahil sa tulong ng mga tulad mo.",
    },
    dt_ops_vulnerable = {
        "Mabigat ang biyahe nitong mga nakaraang araw... sinisikap lang naming makaraos.",
    },
    dt_open_trader_grateful_ip = {
        "Uy - may utang na loob pa ako sa tulong mo. Bukas ang bag ko at aayusin ko ang presyo para sa'yo.",
    },
    dt_open_trader_flirty_ip = {
        "Uy, nandito ka na naman para pasiglahin ang maalikabok na biyahe. Tingnan mo kung ano ang itinabi ko.",
    },
    dt_open_trader_proud_ip = {
        "Magaganda ang nakuha ko sa huling lakad - halika at tingnan mo ang paninda.",
    },
    dt_open_trader_afraid_ip = {
        "Hinaan natin at bilisan - mainit ang daan kanina pagpasok namin.",
    },
    dt_open_trader_sad_ip = {
        "Mabigat ang linggo sa daan... pasensya na, bukas pa rin ang bag ko kung may kailangan ka.",
    },
    dt_open_trader_suspicious_ip = {
        "Teka lang - ipakita mo kamay mo habang nag-uusap tayo ng presyo.",
    },
    dt_open_trader_angry_ip = {
        "Swerte mo nga at binubuksan ko pa itong bag. Sabihin mo na bibilhin mo at huwag mo akong subukan.",
    },
    dt_fw_trader_grateful = {
        "Salamat ulit sa tulong mo sa daan. Kaway ka lang kapag may kailangan ka.",
    },
    dt_fw_trader_flirty = {
        "Huwag ka maging estranghero ha - aabangan kita sa susunod kong ikot.",
    },
    dt_fw_trader_afraid = {
        "Bilisan mo at magtago sa gilid - masyadong tahimik ang paligid.",
    },
    dt_fw_trader_angry = {
        "Dalhin mo sa iba yang pera mo. Tapos na tayo.",
    },
    dt_news_afraid = {
        "Umiwas ka sa malaking kalsada - masama ang kutob ko sa mga balitang narinig namin.",
    },
    dt_rumor_proud_quiet = {
        "Tahimik ang presyo ngayon - salamat sa mga tulad naming nagpapaikot ng suplay.",
    },
    dt_rumor_suspicious_quiet = {
        "Matatag ang presyo - bakit, may balak ka bang ibentang kahina-hinala?",
    },
    dt_trade_live_grateful = {
        "Para sa'yo? Bukas na bukas ang bag ko - pili ka lang.",
    },
    dt_trade_live_flirty = {
        "Lapit ka konti at tingnan mo kung ano ang itinabi ko para sa'yo.",
    },
    dt_trade_live_suspicious = {
        "Mata lang ang gamitin, huwag kamay - sabihin mo kung ano bibilhin mo.",
    },
    dt_trade_live_afraid = {
        "Bilisan natin - ayokong nakabukas nang matagal ang bag sa labas.",
    },
    dt_pt_deal_grateful = {
        "Salamat talaga sa patas na palitan - balik ka lang kahit kailan.",
    },
    dt_pt_deal_proud = {
        "Ganyan ang maayos na kalakalan. May kailangan ka pa ba sa bag?",
    },
    dt_pt_deal_sad = {
        "Salamat... bawat patas na palitan ay malaking tulong para makaraos pa ng isang araw.",
    },
    dt_ay_flirty = {
        "Interesado ka agad sa akin? Sige - magtanong ka lang.",
    },
    dt_idp_suspicious = {
        "Hinay-hinay lang - sabihin mo muna kung sino kasama mo bago ka magtanong ng pangalan.",
    },
})
