-- BRAINROT PROMĚNA v1 (jeden soubor pro Delta i Xeno)
-- Vybraný brainrot z tvojí základny se na TVOJÍ obrazovce promění v jiného: model, animace, texty, prompty i cash.
-- Drží to, i když ho neseš, když ti ho někdo krade a když pak stojí v cizí základně.
-- Je to jen vizuální efekt, na server se nic neposílá.

local VERSION = "Brainrot Proměna v1"

-- Jména ze hry. Převzatá ze skriptu Brainrot Spawner v29, nic z toho není hádané.
-- Když hra něco přejmenuje, mění se to jen tady.
local GAME = {
	plots = { "Plots", "Bases" },
	podiums = "AnimalPodiums",
	spawn = "Spawn",
	claim = "Claim",
	claimHitbox = "Hitbox",
	plotSign = "PlotSign",
	yourBase = "yourbase",
	debris = "Debris",
	indexAttribute = "Index",
	mutationAttributes = { "Mutation", "__mutation" },
	stealingAttribute = "Stealing",
	traitPrefix = "_Trait.",
	traitsBox = "Traits",
	labels = { DisplayName = "title", Rarity = "rarity", Generation = "income", Price = "price", Mutation = "mutation" },
	speciesData = { "Datas", "Animals" },
	rarityData = { "Datas", "Rarities" },
	assets = { "Shared", "BrainrotAssets" },
	assetCache = { "Controllers", "AssetStreamController", "AssetCache" },
	models = { "Models", "Animals" },
	animations = { "Animations", "Animals" },
	idle = "Idle",
	sounds = "Sounds",
	indexGui = "Index",
	promptGui = "ProximityPrompts",
	noticeGuis = { "Notification", "TopNotification" },
}

local MEMORY_FILE = "BrainrotPromena.json"
local OLD_MEMORY_FILE = "BrainrotSpawner_v10.json"
local LOG_FILE = "BrainrotPromena_log.txt"

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local PromptService = game:GetService("ProximityPromptService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")

local function mountGui(gui)
	local homes = {
		function()
			return gethui()
		end,
		function()
			return game:GetService("CoreGui")
		end,
		function()
			return Players.LocalPlayer:WaitForChild("PlayerGui")
		end,
	}
	for _, home in homes do
		if pcall(function()
			gui.Parent = home()
		end) and gui.Parent then
			return
		end
	end
end

local function main()
	if not game:IsLoaded() then
		game.Loaded:Wait()
	end
	local LocalPlayer = Players.LocalPlayer
	local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

	local shared = type(getgenv) == "function" and getgenv() or _G
	if type(shared.BrainrotPromenaCleanup) == "function" then
		pcall(shared.BrainrotPromenaCleanup)
	end

	local executor = type(identifyexecutor) == "function" and tostring((identifyexecutor())) or "?"
	local lowered = string.lower(executor)
	-- Xeno neumí načítat moduly hry a při velkém skenování padá, proto jede pomalu a bez nich.
	local lite = string.find(lowered, "xeno", 1, true) ~= nil
		or not string.find(lowered, "delta", 1, true) and type(getgc) ~= "function"

	local alive = true
	local cleanups = {}
	local function onClose(action)
		table.insert(cleanups, action)
	end
	local function listen(signal, action)
		local link = signal:Connect(action)
		onClose(function()
			link:Disconnect()
		end)
		return link
	end

	local visuals = Instance.new("Folder")
	visuals.Name = "BrainrotPromenaVisuals"
	visuals.Parent = Workspace

	---------------------------------------------------------------- zápisník a hlášení

	local Report = { facts = {}, events = {} }

	function Report.event(text)
		table.insert(Report.events, string.format("%.1f %s", os.clock(), text))
		if #Report.events > 80 then
			table.remove(Report.events, 1)
		end
	end

	function Report.guard(name, action, ...)
		local result = table.pack(pcall(action, ...))
		if not result[1] and not Report.facts["Chyba " .. name] then
			Report.facts["Chyba " .. name] = tostring(result[2])
			warn("[Brainrot Proměna] " .. name .. ": " .. tostring(result[2]))
		end
		return table.unpack(result, 1, result.n)
	end

	pcall(function()
		-- Když hra minule spadla, poslední řádek řekne při čem.
		local last = string.match(readfile(LOG_FILE), "([^\n]+)%s*$")
		if last and not string.find(last, "v klidu", 1, true) then
			Report.facts["Minule skončilo u"] = last
		end
	end)

	local bootLog = ""
	function Report.boot(stage)
		bootLog = bootLog .. string.format("%.1f %s\n", os.clock(), stage)
		pcall(function()
			writefile(LOG_FILE, bootLog)
		end)
	end
	Report.boot("start, " .. executor)

	---------------------------------------------------------------- texty a čísla

	local PLAIN_LETTERS = {
		["à"] = "a", ["á"] = "a", ["è"] = "e", ["é"] = "e", ["ì"] = "i", ["í"] = "i",
		["ò"] = "o", ["ó"] = "o", ["ù"] = "u", ["ú"] = "u", ["ñ"] = "n",
	}
	local MONEY = "%$[%d%.,]+%a*"
	local SUFFIXES = { "K", "M", "B", "T", "Qa", "Qi" }

	local Text = {}

	function Text.key(text)
		local simple = string.gsub(string.lower(tostring(text)), "[\194-\244][\128-\191]*", PLAIN_LETTERS)
		return (string.gsub(simple, "[^%w]", ""))
	end

	function Text.strip(text)
		return (string.match(string.gsub(tostring(text), "<[^>]->", ""), "^%s*(.-)%s*$"))
	end

	function Text.hasAny(text, words)
		local lower = string.lower(text)
		for _, word in words do
			if string.find(lower, word, 1, true) then
				return true
			end
		end
		return false
	end

	function Text.amount(value)
		if type(value) == "number" then
			return value >= 0 and value < math.huge and value or nil
		end
		local digits, suffix = string.match((string.gsub(tostring(value), ",", "")), "([%d%.]+)%s*(%a*)")
		local number = tonumber(digits)
		if not number then
			return nil
		end
		for power, name in SUFFIXES do
			if string.lower(suffix) == string.lower(name) then
				return number * 1000 ^ power
			end
		end
		return number
	end

	function Text.short(number)
		if not number then
			return "?"
		end
		local power = 0
		while number >= 1000 and power < #SUFFIXES do
			number = number / 1000
			power += 1
		end
		if power == 0 then
			return tostring(math.floor(number))
		end
		return string.gsub(string.format("%.1f", math.floor(number * 10 + 1e-6) / 10), "%.0$", "") .. SUFFIXES[power]
	end

	function Text.money(text, number)
		local from, to = string.find(text, MONEY)
		if not from or not number then
			return text
		end
		return string.sub(text, 1, from - 1) .. "$" .. Text.short(number) .. string.sub(text, to + 1)
	end

	function Text.moneyIn(text)
		local found = string.match(text, MONEY)
		return found and Text.amount(string.sub(found, 2)) or nil
	end

	-- Vymění jméno uvnitř textu a nechá být všechno okolo (barvy v rich textu, "is stealing your …").
	function Text.rename(text, from, to)
		if #to.name > #from.name and string.find(to.name, from.name, 1, true) and string.find(text, to.name, 1, true) then
			return text
		end
		for _, name in from.longer or {} do
			-- "Los Matteos" není "Matteo".
			if string.find(text, name, 1, true) then
				return text
			end
		end
		for _, name in { from.name, from.index } do
			local at, stop = string.find(text, name, 1, true)
			if at then
				return string.sub(text, 1, at - 1) .. to.name .. string.sub(text, stop + 1)
			end
		end
		local whole = Text.key(Text.strip(text))
		if whole == from.key or whole == from.nameKey then
			return to.name
		end
		return text
	end

	---------------------------------------------------------------- drobní pomocníci

	local sliceStart = os.clock()
	local sliceLimit = lite and 0.002 or 0.006
	local function breathe()
		if os.clock() - sliceStart > sliceLimit then
			task.wait()
			sliceStart = os.clock()
		end
	end

	local function within(seconds, action)
		local done, result = false, nil
		task.spawn(function()
			local ok, value = pcall(action)
			result, done = ok and value or nil, true
		end)
		local deadline = os.clock() + seconds
		while not done and os.clock() < deadline do
			task.wait()
		end
		return result
	end

	local function best(list, rate)
		local winner, top = nil, -math.huge
		for _, item in list do
			local score = rate(item)
			if score and score > top then
				winner, top = item, score
			end
		end
		return winner, top
	end

	local function stored(path)
		local place = ReplicatedStorage
		for _, name in path do
			place = place and place:FindFirstChild(name)
		end
		return place
	end

	local function gameModule(path)
		local module = not lite and stored(path) or nil
		return module and within(4, function()
			local ok, result = pcall(require, module)
			if not (ok and type(result) == "table") and type(setthreadidentity) == "function" then
				local before = type(getthreadidentity) == "function" and getthreadidentity() or 8
				setthreadidentity(2)
				ok, result = pcall(require, module)
				setthreadidentity(before)
			end
			return ok and type(result) == "table" and result or nil
		end)
	end

	local function copyOf(object)
		local allowed = object.Archivable
		object.Archivable = true
		local ok, copy = pcall(object.Clone, object)
		object.Archivable = allowed
		return ok and copy or nil
	end

	local function flat(a, b)
		return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
	end

	local Memory = { window = {}, sizes = {}, animation = {}, scale = {} }
	pcall(function()
		if isfile(MEMORY_FILE) then
			local saved = HttpService:JSONDecode(readfile(MEMORY_FILE))
			for name in Memory do
				Memory[name] = type(saved[name]) == "table" and saved[name] or Memory[name]
			end
		elseif isfile(OLD_MEMORY_FILE) then
			local saved = HttpService:JSONDecode(readfile(OLD_MEMORY_FILE))
			for index, learned in saved.species or {} do
				Memory.sizes[index], Memory.animation[index] = learned.sizes, learned.animation
			end
			for name, rule in saved.rules or {} do
				local origin = string.match(name, "^size(.+)$")
				if origin and type(rule) == "table" then
					Memory.scale[origin] = rule
				end
			end
		end
	end)
	local function remember()
		pcall(function()
			writefile(MEMORY_FILE, HttpService:JSONEncode(Memory))
		end)
	end

	---------------------------------------------------------------- vzácnosti a seznam brainrotů

	local rgb = Color3.fromRGB
	local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new()

	local RARITIES = {
		{ name = "OG", color = rgb(255, 215, 0), stripe = BLACK },
		{ name = "Secret", color = WHITE, stripe = BLACK },
		{ name = "Brainrot God", color = rgb(255, 80, 80), rainbow = true },
		{ name = "Mythic", color = rgb(255, 80, 80) },
		{ name = "Legendary", color = rgb(255, 234, 0) },
		{ name = "Epic", color = rgb(170, 0, 255) },
		{ name = "Rare", color = rgb(0, 175, 255) },
		{ name = "Common", color = rgb(8, 190, 66) },
	}
	local OTHER_RARITY = { name = "Jiné", color = rgb(160, 165, 190) }

	local function rarityOf(name)
		local wanted = Text.key(name or "")
		for rank, rarity in RARITIES do
			if Text.key(rarity.name) == wanted then
				return rarity, rank
			end
		end
		return nil, #RARITIES + 1
	end

	-- Záložní seznam pro Xeno (Delta si bere čerstvý přímo ze hry): vzácnost, jména, výdělky, ceny.
	local SPECIES_LIST = [==[
#OG
Skibidi Toilet;John Pork;Headless Horseman;Meowl;Strawberry Elephant;Spyder Elephant
500M 550M 650M 700M 750M 1B
500B 500B 650B 650B 750B 1T
#Secret
Gold Egg;Gold Elf;Wheelchair Granny;Coffin Tung Tung Tung Sahur;Jackorilla;Bisonte Giuppitere;Karkerkar Kurkur;La Vacca Saturno Saturnita;Los Matteos;Sammyni Spyderini;Trenostruzzo Turbo 4000;Chimpanzini Spiderini;Torrtuginni Dragonfrutini;Dul Dul Dul;Blackhole Goat;Chachechi;Agarrini la Palini;Los Spyderinis;Extinct Tralalero;La Cucaracha;Los Tortus;Los Tralaleritos;Zombie Tralala;Vulturino Skeletono;Boatito Auratito;Guerriro Digitale;Yess my Examen;La Karkerkar Combinasion;La Vacca Prese Presente;Reindeer Tralala;Extinct Matteo;Las Tralaleritas;Rocco Disco;Pumpkini Spyderini;Frankentteo;Job Job Job Sahur;Los Trios;Karker Sahur;Las Vaquitas Saturnitas;Los Karkeritos;Santteo;Fishboard;Buntteo;La Vacca Jacko Linterino;Triplito Tralaleritos;Paradiso Axolottino;Trickolino;GOAT;Honey Honey Narwhal;Giftini Spyderini;Bombardiro Vaccariro;Graipuss Medussi;Love Love Love Sahur;Perrito Burrito;La Vacca Lepre Lepreino;1x1x1x1;Los Treaters;Easter Easter Easter Sahur;Hippo Golazo;Los Cucarachas;Craburger;Please my Present;Cuadramat and Pakrahmatmamat;Gelato Lumacho;Torrtuginni Festivini;Berryno;Bunnyman;Los Jobcitos;Nooo My Hotspot;Tung Tung Tung Sahur;Grim Cheese;Ski Ski Skunki;Capibaro Celestino;Co Co Co Sahur;Pelican Pachetto;Agarrini la Coalini;La Sahur Combinasion;List List List Sahur;Telemorte;Yess my Resume;Bunny Bunny Bunny Sahur;To to to Sahur;Toro Españolo;Glaciator;Los Sigmas;Pin Pin Pengu;Gelatina Volatina;Jack and Karen;Keyman;25;Pirulitoita Bicicleteira;Pot Hotspot;Bling Luming;Rexino Ramino;Santa Hotspot;Skooter Skelly;Ref Ref Ref Sahur;Buho de Volto;Horegini Boom;Naughty Naughty;Pot Pumpkin;Quesadilla Crocodila;Rockarino Rockara;Rocketini Frostini;Bunito Bunito Spinito;Cupid Cupid Sahur;Los Cornis;Rosatops Triceratino;Snowfanto Elefanto;Ho Ho Ho Sahur;Mi Gatito;Octoball;Brunito Marsito;Chicleteira Bicicleteira;Cupid Hotspot;Eid Eid Eid Sahur;Quesadillo Vampiro;Marino Submarino;Rock and Kevin;Santalucci Natalucci;4th Bros;Flancito;Luck Luck Luck Sahur;Burrito Bandito;Chicleteirina Bicicleteirina;Chill Puppy;Granny;Aquarino;Los Bunitos;Los Quesadillas;Zombie Bowl;Arcadopus;Gub;Noo my Candy;Tris di Dolcini;Chicken Zombie;Los Nooo My Hotspotsitos;Serafinna Medusella;Var Var Var;Ski Ski Tree;Flipa Sandala;Noo my Present;Rang Ring Bus;Ombrello Topolino;Strawberrita;Los Mi Gatitos;Syrup Samurai;Burrito Bat;Los Chicleteiras;Noo my Eggs;Fangaro Lupino;Zebrino Pianino;Timmy Bros;Sir Mangus;67;Donkeyturbo Express;John Doe;Los Keymen;Gingee and Tree;Sushi Inu;Bananito Skelito;Los Burritos;Los Mobilis;La Grande Combinasion;Conetto Morsetto;Los 25;Futbolini Skatini;Noobini Bros;Dino Gingerino;Tacorillo Crocodillo;Mariachi Corazoni;Pogo Pogo Penguin;Noo my Heart;Spooky Kart;Swag Soda;Bacuru and Egguru;Los 67;Noo my Gold;Chimnino;Gattino Hydrantino;Money Money Cat;Bananito;Chicleteira Noelteira;Los Combinasionas;Nuclearo Dinossauro;Coco and Mallo;Baskito;Chicleteira Surfeiteira;Los Sweethearts;Motorino Bumbino;Tacorita Bicicleta;Camera Ramena;Spinny Hammy;Santa Jockey;Chicleteira Cupideira;DJ Panda;Las Sis;Deputy Leopard;Girafini Raftini;Los Candies;Snailo Clovero;Los Planitos;Chicleteira Champeona;Peschito Machito;Cigno Fulgoro;Frullato Framingo;Los Hotspotsitos;Los Jolly Combinasionas;Los Spooky Combinasionas;Mieteteira Bicicleteira;Churrito Bunnito;Money Money Puggy;Qamar Camelamp;Capitano Gullini;Bat-in-the-Box;Celularcini Viciosini;Los Fruits;Balloon Baboon;La Extinct Grande;Los Bros;Elf-in-the-Box;Fang Fang Draculang;La Spooky Grande;Chillin Chili;Chipso and Queso;Money Money Reindeer;Tuff Toucan;Tacoturbo Tacorito;Oni Oni Panda;Ranito Pepito;Gobblino Uniciclino;Globa Steppa;Noodle Noodle Poodle;Tralaledon;Los Mariachis;Sand Sand Sand;W or L;Esok Sekolah;La Jolly Grande;Los Cupids;Puffino Builderino;Pum Pum Pum;Los Primos;Tang Tang Krampulang;Eviledon;Bufalino Boomberino;Honey Honey Bear;Los Tacoritas;Esok Goala;Fragola La La La;Lovin Rose;Noo my Examen;Noo my Resume;Abyssaloco;Coco and Mango;Tang Tang Keletang;Dug dug dug;Ketupat Kepat;La Taco Combinasion;Boo Boo Rocket;Tictac Sahur;La Lucky Grande;La Romantic Grande;Los Puggies;Orcaledon;Swaggy Bros;Jacko Jakat;Tosto Dino;Gym Bros;Ketchuru and Musturu;Los Tangcitos;Rico Dinero;Gold Gold Gold;Jolly Jolly Sahur;Lavadorito Spinito;Orbi Mochi;Globatron;Money Money Bros;Chicli Chicla;Nachorilla;Scorpino Coasterino;Garama and Madundung;La Anniversary Grande;Nacho Spyder;Rosetti Tualetti;Pretzo Robo;Renito Cabinito;Caylusaurus;Hopilikalika Hopilikalako;La Easter Grande;Steakini Fattini;Cloverat Clapat;La Summer Grande;Los Tictacs;Spaghetti Tualetti;Spinny Bros;Grabatron;Pop Pop Petalini;Spooky Spooky Sahur;Tang Bros;Quackini Snackini;Queen Bee;Ventoliero Pavonero;Guest 666;Festive 67;Panda Popanda;Gorillo Subwoofero;Examen Bros;Los Spaghettis;Rubrikiko;Sammyni Fattini;Candini Fluffini;Capitano Americano;Rubiko and Kubiko;Ginger Gerat;Los Chillis;Los Hackers;La Ginger Sekolah;X-Mas Spirit;Bird Bros;Cangurato Gelato;Cobra Gelato;Boppin Bunny;Spooky and Pumpky;Lavamanta;Nacho Bros;Tirilikalika Tirilikalako;Gold and Diamond;S'more Serat;Scorpi Inferni;Sammyni Truckini;Yetimatic;Duggy Bros;La Food Combinasion;Flying Dutchman;Tic Bros;La Fuse Machine;La Secret Combinasion;Los Admins;Sammyni Spookyni;Cash or Card;Fragrama and Chocrama;La Casa Boo;Bearito Cabinito;Papafrito;Spooketti Tualetti;Los Sekolahs;Sammyni Cakini;Scorpi Bros;Foxini Lanternini;Popcuru and Fizzuru;Fishino Clownino;Lionello Casarello;Rudo Frigo;Ball Bros;Pancake and Syrup;Reinito Sleighito;Jolletti Tualetti;Fortunu and Cashuru;Los Amigos;Pizza and Ranch;Burguro And Fryuro;Scarino Crowino;Cooki and Milki;Ketupat Bros;Machine Bros;Antonio;Los Secret Combinasionas;Skelly and Coffy;Capitano Moby;La Breakfast Combinasion;Rosey and Teddy;Bunny and Eggy;Bumbatron;Celestial Pegasus;Cerberus;Jelly Moby;Venuspino;Puppetmaster;Sammyni Bros;Medusini and Demonini;Cola Cat;Elefanto Frigo;Hydra Bunny;Kalika Bros;Jolly Moby;Digi Narwhal;Kraken;La Supreme Combinasion;Cabin Bros;Arcadragon;Festivora;Orchidox;Hydra Serpent;Love Love Bear;Moby Bros;Scary Bros;Kitsune;Arca Bros;Draculino;Dragon Cannelloni;Signore Carapace;Hydra Dragon Cannelloni;Polaroidini;Dragon Skeletonini;Dragon Gingerini;Plant Bros;Dragon Aquanini;Dragon Frostini;Griffin;Los Dragons;Phoenix;Krampus
0 0 0 0 315K 325K 325K 325K 325K 330K 335K 350K 350K 375K 400K 400K 425K 425K 450K 475K 500K 500K 500K 500K 525K 550K 575K 600K 600K 600K 625K 650K 650K 650K 700K 700K 700K 725K 750K 750K 800K 825K 850K 850K 875K 900K 900K 950K 950K 999.9K 1M 1M 1M 1M 1.1M 1.1M 1.2M 1.25M 1.25M 1.25M 1.3M 1.3M 1.4M 1.4M 1.4M 1.5M 1.5M 1.5M 1.5M 1.5M 1.6M 1.6M 1.7M 1.75M 1.75M 1.85M 2M 2M 2M 2.1M 2.25M 2.25M 2.25M 2.3M 2.3M 2.3M 2.4M 2.4M 2.4M 2.5M 2.5M 2.5M 2.6M 2.6M 2.6M 2.6M 2.7M 2.75M 2.75M 3M 3M 3M 3M 3M 3M 3.1M 3.1M 3.1M 3.2M 3.2M 3.2M 3.2M 3.5M 3.5M 3.5M 3.5M 3.5M 3.6M 3.6M 3.6M 3.75M 3.75M 3.75M 4M 4M 4M 4M 4.2M 4.2M 4.5M 4.5M 5M 5M 5M 5.25M 5.5M 5.5M 5.5M 5.5M 5.75M 6M 6M 6M 6.5M 6.5M 6.5M 6.7M 7M 7M 7M 7.25M 7.25M 7.25M 7.5M 7.5M 7.5M 7.5M 7.75M 8M 8M 8.5M 8.5M 8.5M 10M 10M 10M 11M 11M 12M 12.5M 12.5M 12.5M 13M 13M 13M 13.5M 13.5M 13.5M 14M 14.5M 14.5M 15M 15M 15M 15M 15.5M 16M 16M 16.5M 16.5M 16.5M 17M 17M 17.25M 17.5M 17.5M 17.5M 18M 18M 18M 18.5M 18.5M 19M 19M 20M 20M 20M 20M 20M 20M 21M 21M 21M 22M 22.5M 22.5M 23M 23.5M 23.5M 24M 24M 24.5M 24.5M 25M 25M 25M 26M 26M 27M 27M 27.5M 27.5M 27.5M 27.5M 30M 30M 30M 30M 30M 30M 31M 31M 31M 31.5M 31.5M 32M 32M 32M 32.5M 32.5M 32.5M 32.5M 32.5M 33.3M 33.5M 33.5M 35M 35M 35M 37.5M 37.5M 40M 40M 40M 40M 40M 41M 41M 42.5M 42.5M 42.5M 42.5M 45M 45M 45M 46M 47M 47M 47.5M 47.5M 47.5M 50M 50M 50M 50M 52.5M 52.5M 55M 55M 55M 55M 60M 60M 60M 60M 61.5M 62.5M 62.5M 62.5M 64M 65M 65M 65M 66.6M 67M 67M 68M 70M 70M 70M 70M 72.5M 72.5M 72.5M 75M 75M 75M 75M 76M 77.5M 77.5M 77.5M 80M 80M 82.5M 82.5M 82.5M 85M 85M 85M 87.5M 87.5M 90M 90M 92.5M 94M 95M 95M 95M 97.5M 100M 100M 100M 105M 105M 107.5M 110M 110M 110M 115M 115M 120M 120M 120M 125M 125M 125M 127.5M 130M 130M 130M 135M 135M 140M 145M 145M 150M 150M 155M 160M 165M 165M 170M 172.5M 175M 175M 175M 175M 177.5M 177.5M 180M 185M 185M 185M 190M 195M 200M 200M 200M 205M 215M 215M 215M 220M 225M 225M 230M 240M 250M 250M 250M 275M 300M 300M 325M 350M 350M 375M 400M 400M 425M 425M 450M
0 0 0 500M 80M 80M 80M 80M 80M 85M 90M 100M 125M 150M 75M 85M 80M 125M 125M 110M 100M 100M 100M 110M 115M 120M 130M 160M 160M 160M 140M 150M 150M 165M 175M 175M 175M 185M 200M 200M 210M 215M 225M 225M 230M 235M 235M 237.5M 237.5M 240M 250M 250M 250M 250M 255M 255.5M 275.5M 300M 300M 300M 350M 350M 400M 400M 400M 500M 500M 500M 500M 500M 510M 510M 525M 525M 525M 535M 550M 550M 550M 562.5M 575M 575M 575M 580M 580M 580M 590M 590M 590M 600M 600M 600M 625M 625M 625M 625M 650M 650M 650M 700M 700M 700M 700M 700M 900M 715M 715M 715M 720M 725M 725M 725M 750M 750M 750M 750M 750M 775M 775M 775.5M 800M 800M 800M 850M 850M 850M 850M 865M 865M 875M 875M 900M 900M 900M 950M 1B 1B 1B 1B 1.05B 1.1B 1.1B 1.1B 1.2B 1.2B 1.25B 1.1B 1.2B 1.2B 1.2B 1.2B 1.2B 1.225B 1.2B 1.25B 1.25B 1.25B 1.275B 1.3B 1.3B 1.4B 1.4B 1.4B 1B 1.5B 1.5B 1.6B 1.6B 1.7B 1.5B 1.75B 1.75B 1.8B 1.8B 1.8B 1.85B 1.85B 1.85B 1.9B 1.9B 1.9B 2B 2B 2B 2.5B 2.05B 2.1B 2.1B 2.2B 2.2B 2.2B 2.3B 2.3B 2.4B 2.5B 2.5B 2.5B 2.6B 2.6B 2.6B 2.7B 2.75B 2.8B 2.8B 3B 3B 3B 3B 3B 3B 2.6B 2.6B 2.6B 2.7B 2.7B 2.7B 3B 3.2B 3.25B 2.6B 2.8B 2.9B 2.9B 2.5B 2.5B 2.5B 2.7B 2.75B 2.8B 2.8B 2.8B 3B 3B 3B 3B 3B 3B 3.5B 3.5B 3.5B 3.7B 3.7B 3.75B 3.8B 3.85B 4B 4B 4B 4.2B 4.2B 4.2B 4.2B 4.2B 4.3B 4.5B 4.5B 5B 5B 5B 6B 6B 7B 7B 7B 7B 7B 7.2B 7.25B 7.5B 7.5B 7.5B 7.5B 8B 8B 8B 8.5B 9B 9B 9.25B 9.25B 9.25B 10B 10B 10B 10B 11B 11B 12.5B 12.5B 12.5B 12.5B 15B 15B 15B 15B 15.15B 15B 15B 15.25B 15.4B 15.5B 15.5B 15.5B 15.6B 16B 16B 17.5B 20B 20B 20B 20B 21B 21B 21B 22.5B 22.5B 22.5B 23B 23B 23.5B 23.5B 23.5B 25B 25B 25.25B 25.25B 25.25B 25.5B 25.5B 25.5B 27.5B 27.5B 30B 30B 32.5B 34B 35B 35B 35B 37.5B 40B 40B 40B 42.5B 42.5B 43.5B 45B 45B 45B 47.5B 47.5B 48.5B 48.5B 48.5B 50B 50B 50B 52.5B 55B 55B 55B 57.5B 57.5B 60B 65B 65B 75B 75B 100B 125B 130B 130B 135B 140B 150B 150B 150B 150B 155B 155B 165B 125B 175B 175B 185B 195B 200B 200B 200B 205B 215B 215B 215B 220B 225B 225B 230B 240B 250B 250B 250B 275B 300B 300B 325B 350B 350B 375B 400B 400B 425B 425B 450B
#Brainrot God
Corn Corn Corn Sahur;Cocofanto Elefanto;Girafa Celestre;Gattatino Neonino;Gattatino Nyanino;Chihuanini Taconini;Matteo;Tralalero Tralala;Los Crocodillitos;Tigroligre Frutonni;Money Money Man;Espresso Signora;Odin Din Din Dun;Statutino Libertino;Tipi Topi Taco;Unclito Samito;Alessio;Tralalita Tralala;Tukanno Bananno;Orcalero Orcala;Extinct Ballerina;Vampira Cappucina;Trenostruzzo Turbo 3000;Jacko Jack Jack;Urubini Flamenguini;Capi Taco;Divino Platypio;Los Chihuaninis;Gattito Tacoto;Trippi Troppi Troppa Trippa;Sundrilla Sundae;Las Capuchinas;Vampi Ribbitini;Ballerino Lololo;Koala Parabala;Pineaplino;Bulbito Bandito Traktorito;Santa Corni;Los Tungtungtungcitos;Ballerina Peppermintina;Pakrahmatmamat;Los Bombinitos;Brr es Teh Patipum;Piccione Macchina;Pakrahmatmatina;Bombardini Tortinii;Tractoro Dinosauro;Los Orcalitos;Crabbo Limonetta;Cacasito Satalito;Orcalita Orcala;Aquanaut;Mummy Ambalabu;Snailenzo;Squalanana;Tartaruga Cisterna;Lazy Ducky;Trenotubo Axolotrico 9000;Ginger Globo;Yeti Claus;Granchiello Spiritell;Los Tipi Tacos;Tootini Shrimpini;Frio Ninja;Lumaca Malefica;Quackalena;Buho de Noelo;Boba Panda;Bunny Tralala;Piccionetta Machina;Bambu Bambu Sahur;Los Gattitos;Mastodontico Telepiedone;Chrismasmamat;Anpali Babel;Astrolero Cervalero;Lemonita Splashita;Noo La Polizia;Hippo Jacuzzo;Luv Luv Luv;Cappuccino Clownino;Brasilini Berimbini;Mummelo Bandello;Patteo;Belula Beluga;Krupuk Pagi Pagi;Skull Skull Skull;Cocoa Assassino;Frognog;Tentacolo Tecnico;Ginger Cisterna;Pandanini Frostini;Dolphini Jetskini;Pop Pop Sahur;Karkerheart Luvkur;Appelini;Skul Skuli Skuli;Clovkur Kurkur;Eggdin Egg Egg Dun;Penguino Ornamino;Beavo Potto;Dumborino Miracello;Flippo Marino;Robo Grafito;Tortuginni Sandcastlini;Tenini Ballini;Candi Corni;Slushi Huski;Piggino Dolcino;Mortaruga;Puffin Muffin;Nutcracker
250 19K 20K 35K 35K 45K 50K 50K 55K 60K 65K 70K 75K 75K 75K 75K 85K 100K 100K 100K 125K 125K 150K 150K 150K 155K 160K 160K 165K 175K 180K 185K 185K 200K 200K 200K 205K 207.5K 210K 215K 215K 220K 225K 225K 225K 225K 230K 235K 235K 240K 240K 245K 250K 250K 250K 250K 255K 255K 257.5K 257.5K 260K 260K 260K 265K 265K 265K 267.5K 270K 270K 270K 275K 275K 275K 277.5K 280K 280K 280K 280K 282.5K 282.5K 285K 285K 285K 287.5K 290K 290K 290K 291K 292.5K 292.5K 293.5K 294K 294.5K 295K 297.5K 300K 300K 305K 310K 310K 315K 315K 316K 317.5K 317.5K 320K 321K 322.5K 323K 324K 324.5K 324.75K
45M 6.5M 7.5M 7.5M 7.5M 8.5M 10M 10M 12.5M 15M 17.5M 25M 15M 20M 20M 20M 17.5M 20M 22.5M 25M 23.5M 24.5M 25M 30M 30M 31M 32M 32M 32.5M 30M 31M 32.5M 32.5M 35M 35M 35M 35M 36M 37.5M 37.5M 37.5M 42.5M 40M 40M 40.5M 50M 42.5M 45M 46M 45M 45M 45.5M 45M 45M 45M 45M 45.5M 45.5M 45.7M 45.7M 46M 46M 46M 46.5M 46.5M 46.5M 46.7M 47M 47M 47M 47.5M 47.5M 47.5M 47.75M 48M 48M 48M 67M 48.25M 48.25M 48.5M 55M 55M 57.5M 60M 60M 60M 61M 62.5M 62.5M 63.5M 64M 64.5M 65M 67.5M 69M 69M 70M 72.5M 72.5M 75M 75M 75.5M 76M 76M 77M 77.5M 78M 78.25M 78.5M 78.5M 79M
#Mythic
Tob Tobi Tobi;Frigo Camelo;Orangutini Ananassini;Rhino Toasterino;Bombardiro Crocodilo;Brutto Gialutto;Spioniro Golubiro;Bombombini Gusini;Zibra Zubra Zibralini;Tigrilini Watermelini;Avocadorilla;Cavallo Virtuoso;Gorillo Watermelondrillo;Stoppo Luminino;Lerulerulerule;Ganganzelli Trulala;Te Te Te Sahur;Rhino Helicopterino;Magi Ribbitini;Tracoducotulu Delapeladustuz;Jingle Jingle Sahur;Los Noobinis;Cachorrito Melonito;Spongini Quackini;Bee Loco;Carloo;Harpuccino;Cocoteddy;Carrotini Brainini;Centrucci Nuclucci;Toiletto Focaccino;Jacko Spaventosa;Bananito Bandito;Tree Tree Tree Sahur;Fizzy Soda;Frostino Vampiro;Berenjello Angello;Bucketoro;Tic Tic Ribbit
8.5 2K 2.1K 2.15K 2.5K 3K 3.5K 5K 6K 6.5K 7K 7.5K 8K 8K 8.75K 9K 9.5K 11K 11.5K 12K 12.25K 12.5K 13K 13K 13.5K 13.5K 14K 15K 15K 15.5K 16K 16.25K 16.5K 17K 17.25K 17.5K 18K 18.25K 18.75K
3.5M 350K 400K 450K 500K 600K 750K 1M 1.5M 1.75M 2M 2.5M 3M 3M 3.5M 3.75M 4M 4.1M 4.2M 4.2M 4.3M 4.3M 4.4M 4.4M 4.5M 4.5M 4.6M 4.7M 4.75M 4.8M 4.85M 4.8M 4.9M 4.9M 4.9M 5.25M 5.5M 5.75M 6.25M
#Legendary
Burbaloni Loliloli;Chimpanzini Bananini;Ballerina Cappuccina;Chef Crabracadabra;Lionel Cactuseli;Glorbo Fruttodrillo;Quivioli Ameleonni;Blueberrinni Octopusini;Clickerino Crabo;Caramello Filtrello;Pipi Potato;Strawberrelli Flamingelli;Cocosini Mama;Bandito Axolito;Pandaccini Bananini;Quackula;Pi Pi Watermelon;Buho del Cielo;Sigma Boy;Chocco Bunny;Puffaball;Sigma Girl;Sealo Regalo;Buho de Fuego;Electro Quacko;Seraphino Gruyero
200 300 500 600 650 750 900 1K 1K 1.05K 1.1K 1.15K 1.2K 1.225K 1.25K 1.275K 1.3K 1.35K 1.35K 1.4K 1.5K 1.8K 1.825K 1.85K 1.85K 1.9K
35K 50K 100K 150K 175K 200K 225K 250K 250K 255K 265K 275K 285K 290K 300K 310K 315K 325K 325K 327.5K 330K 340K 342.5K 345K 345K 347.5K
#Epic
Cappuccino Assassino;Brr Brr Patapim;Avocadini Antilopini;Trulimero Trulicina;Bambini Crostini;Malame Amarele;Bananita Dolphinita;Perochello Lemonchello;Brri Brri Bicus Dicus Bombicus;Avocadini Guffo;Ti Ti Ti Sahur;Mangolini Parrocini;Penguino Pumpkino;Frogato Pirato;Gato Celesto;Salamino Penguino;Doi Doi Do;Penguin Tree;Wombo Rollo;Penguino Cocosino;Mummio Rappitto
75 100 115 125 135 140 150 160 175 225 225 235 235 240 250 250 260 270 275 300 325
10K 15K 17.5K 20K 22.5K 23.5K 25K 27.5K 30K 35K 37.5K 38.5K 38.5K 39K 40K 40K 41K 42K 42.5K 45K 47.5K
#Rare
Trippi Troppi;Gangster Footera;Bandito Bobritto;Boneca Ambalabu;Cacto Hipopotamo;Ta Ta Ta Ta Sahur;Cupcake Koala;Tric Trac Baraboom;Frogo Elfo;Pipi Avocado;Pengolino Nuvoletto;Pinealotto Fruttarino
15 30 35 40 50 55 60 65 67 70 72 75
2K 4K 4.5K 5K 6.5K 7.5K 8K 9K 9.2K 9.5K 9.6K 9.75K
#Common
Noobini Pizzanini;Lirilì Larilà;Tim Cheese;Fluriflura;Talpa Di Fero;Svinina Bombardino;Noobini Santanini;Raccooni Jandelini;Pipi Kiwi;Tartaragno;Holy Arepa;Pipi Corni
1 3 5 7 9 10 11 12 13 13 14 14
25 250 500 750 1K 1.25K 1.3K 1.3K 1.5K 1.5K 1.7K 1.75K
]==]

	local Species = { list = {}, byKey = {}, byName = {}, source = "" }

	function Species.add(index, info)
		local id = Text.key(index)
		if type(index) ~= "string" or id == "" or Species.byKey[id] then
			return nil
		end
		local style, rank = rarityOf(info.Rarity)
		local name = type(info.DisplayName) == "string" and info.DisplayName or index
		local species = {
			index = index,
			name = name,
			key = id,
			nameKey = Text.key(name),
			rarity = info.Rarity and tostring(info.Rarity) or nil,
			style = style or OTHER_RARITY,
			rank = rank,
			income = Text.amount(info.Generation or info.Income),
			price = Text.amount(info.Price),
		}
		table.insert(Species.list, species)
		table.clear(Species.byName)
		Species.byKey[id] = species
		Species.byKey[species.nameKey] = Species.byKey[species.nameKey] or species
		return species
	end

	function Species.sort()
		table.sort(Species.list, function(a, b)
			if a.rank ~= b.rank then
				return a.rank < b.rank
			end
			if (a.income or 0) ~= (b.income or 0) then
				return (a.income or 0) > (b.income or 0)
			end
			return a.index < b.index
		end)
	end

	function Species.load()
		for index, info in gameModule(GAME.speciesData) or {} do
			if type(info) == "table" and info.Rarity and (info.Generation or info.Income or info.Price) then
				pcall(Species.add, index, info)
			end
		end
		Species.source = "ze hry"
		if #Species.list < 20 then
			Species.source = "seznam uvnitř skriptu"
			for rarity, names, incomes, prices in string.gmatch(SPECIES_LIST, "#([^\n]+)\n([^\n]+)\n([^\n]+)\n([^\n]+)") do
				local income, price = string.split(incomes, " "), string.split(prices, " ")
				for place, name in string.split(names, ";") do
					breathe()
					Species.add(name, { Rarity = rarity, Generation = income[place], Price = price[place] })
				end
			end
		end
		-- Nováčci, které seznam ještě nezná, ale hra už jejich model má.
		local models = stored(GAME.models)
		for _, model in models and models:GetChildren() or {} do
			breathe()
			if not Species.byKey[Text.key(model.Name)] and model:FindFirstChildWhichIsA("BasePart", true) then
				Species.add(model.Name, {})
			end
		end
		Species.sort()
	end

	function Species.of(model)
		local index = model:GetAttribute(GAME.indexAttribute)
		local name = type(index) == "string" and index or model.Name
		local species = Species.byName[name]
		if species == nil then
			species = Species.byKey[Text.key(name)] or false
			Species.byName[name] = species
		end
		return species or nil
	end

	-- Delší jména, ve kterých se tohle jméno schovává.
	function Species.longer(species)
		local list = {}
		for _, other in Species.list do
			if other ~= species and #other.name > #species.name and string.find(other.name, species.name, 1, true) then
				table.insert(list, other.name)
			end
		end
		return list
	end

	function Species.mutationOf(model)
		for _, name in GAME.mutationAttributes do
			local mutation = model:GetAttribute(name)
			if type(mutation) == "string" and mutation ~= "" and not table.find({ "None", "Default", "Normal" }, mutation) then
				return mutation
			end
		end
		return nil
	end

	---------------------------------------------------------------- měření modelů

	local Shape = {}

	function Shape.root(object)
		return object:IsA("BasePart") and object
			or object:IsA("Model") and object.PrimaryPart
			or object:FindFirstChildWhichIsA("BasePart", true)
	end

	-- Díly těla bez doplňků od traitů.
	function Shape.body(object)
		local parts, skipped = object:IsA("BasePart") and { object } or {}, {}
		for _, item in object:GetDescendants() do
			if skipped[item.Parent] or string.sub(item.Name, 1, #GAME.traitPrefix) == GAME.traitPrefix then
				skipped[item] = true
			elseif item:IsA("BasePart") then
				table.insert(parts, item)
			end
		end
		return parts
	end

	function Shape.frame(object)
		if object:IsA("Attachment") then
			return object.WorldCFrame
		elseif object:IsA("BasePart") then
			return object.CFrame
		end
		return object:IsA("PVInstance") and object:GetPivot() or nil
	end

	function Shape.bounds(object)
		local low, high = nil, nil
		for pass = 1, 2 do
			for _, part in Shape.body(object) do
				if pass == 2 or part.Transparency < 1 then
					local frame, size = part.CFrame, part.Size / 2
					local right, up, look = frame.RightVector, frame.UpVector, frame.LookVector
					local half = Vector3.new(
						math.abs(right.X) * size.X + math.abs(up.X) * size.Y + math.abs(look.X) * size.Z,
						math.abs(right.Y) * size.X + math.abs(up.Y) * size.Y + math.abs(look.Y) * size.Z,
						math.abs(right.Z) * size.X + math.abs(up.Z) * size.Y + math.abs(look.Z) * size.Z
					)
					low = low and low:Min(frame.Position - half) or frame.Position - half
					high = high and high:Max(frame.Position + half) or frame.Position + half
				end
			end
			if low then
				break
			end
		end
		return low, high
	end

	-- Pořadové číslo dílu stejného jména je u všech kopií jednoho modelu stejné, takže jde o stálé označení dílu.
	function Shape.numbered(model)
		local parts, count = {}, {}
		for _, part in Shape.body(model) do
			count[part.Name] = (count[part.Name] or 0) + 1
			parts[part.Name .. "#" .. count[part.Name]] = part
		end
		return parts
	end

	function Shape.sizes(model)
		local sizes = {}
		for _, part in Shape.body(model) do
			local size = part.Size.Magnitude
			if size > 0.05 then
				local known = sizes[part.Name] or { 0, 0 }
				sizes[part.Name] = { known[1] + 1, math.max(known[2], size) }
			end
		end
		return sizes
	end

	function Shape.biggest(sizes)
		local list, result = {}, {}
		for name, size in sizes do
			table.insert(list, { name = name, size = size })
		end
		table.sort(list, function(a, b)
			return a.size[2] > b.size[2]
		end)
		for place = 1, math.min(#list, 6) do
			result[list[place].name] = { list[place].size[1], math.floor(list[place].size[2] * 1000 + 0.5) / 1000 }
		end
		return result
	end

	local function middle(numbers, share)
		table.sort(numbers)
		return numbers[math.max(math.ceil(#numbers * (share or 0.5)), 1)]
	end

	-- Kolikrát je první model větší než druhý (medián přes stejnojmenné díly).
	function Shape.ratio(sizes, other)
		for _, sameCount in { true, false } do
			local ratios = {}
			for name, size in sizes do
				local match = other[name]
				if match and (not sameCount or match[1] == size[1]) then
					table.insert(ratios, size[2] / match[2])
				end
			end
			if #ratios > 0 then
				return middle(ratios)
			end
		end
		return nil
	end

	-- Vrátí funkci, která změří výšku temene i během animace (kosti u skinovaných modelů).
	function Shape.gauge(model)
		local pieces, bones, seed = {}, {}, nil
		for _, part in Shape.body(model) do
			if part.Transparency < 0.7
				and not Text.hasAny(part.Name, { "hitbox", "vfx", "effect", "aura", "glow", "shadow" }) then
				local size = part.Size
				local piece = { part = part, half = size / 2, mesh = not part:IsA("Part"), volume = size.X * size.Y * size.Z }
				table.insert(pieces, piece)
				if not seed or piece.volume > seed.volume then
					seed = piece
				end
			end
		end
		for _, item in model:GetDescendants() do
			if item:IsA("Bone") then
				table.insert(bones, item)
			end
		end
		local function span(piece)
			local frame, half = piece.part.CFrame, piece.half
			local x, y, z = frame.RightVector.Y * half.X, frame.UpVector.Y * half.Y, frame.LookVector.Y * half.Z
			local box = math.abs(x) + math.abs(y) + math.abs(z)
			local round = math.sqrt(x * x + y * y + z * z)
			return frame.Position.Y - box, frame.Position.Y + (piece.mesh and (box + round) / 2 or box)
		end
		local kept, done = { seed }, {}
		if seed then
			local low, high = span(seed)
			done[seed] = true
			for _ = 1, 8 do
				local grew = false
				for _, piece in pieces do
					local bottom, top = span(piece)
					if not done[piece] and bottom <= high + 1 and top >= low - 1.5 then
						done[piece], grew = true, true
						low, high = math.min(low, bottom), math.max(high, top)
						table.insert(kept, piece)
					end
				end
				if not grew then
					break
				end
			end
		end
		return function()
			local top, rest, now = -math.huge, -math.huge, -math.huge
			for _, piece in kept do
				local _, high = span(piece)
				top = math.max(top, high)
			end
			for _, bone in bones do
				rest = math.max(rest, bone.WorldPosition.Y)
				now = math.max(now, bone.TransformedWorldCFrame.Position.Y)
			end
			if top == -math.huge then
				return nil
			end
			return top + (rest > -math.huge and now - rest or 0)
		end
	end

	---------------------------------------------------------------- základny, podstavce a kdo kde stojí

	local World = { mine = nil, reason = "nenalezena", samples = {}, surveyedAt = -math.huge }

	function World.plots()
		for _, name in GAME.plots do
			local folder = Workspace:FindFirstChild(name)
			if folder then
				return folder:GetChildren()
			end
		end
		return {}
	end

	local slotCache = setmetatable({}, { __mode = "k" })

	function World.slots(plot)
		local podiums = plot:FindFirstChild(GAME.podiums) or best(plot:GetChildren(), function(child)
			return Text.hasAny(child.Name, { "podium", "slot", "pedestal" }) and #child:GetChildren() or nil
		end)
		local children = podiums and podiums:GetChildren() or {}
		local cached = slotCache[plot]
		if cached and cached.count == #children and os.clock() - cached.at < 20 then
			return cached.list
		end
		local list = {}
		for _, podium in children do
			local stand = podium:FindFirstChild(GAME.spawn, true)
			local low, high = Shape.bounds(stand or podium)
			if (low or stand) and (stand or tonumber(podium.Name)) then
				local frame = Shape.frame(stand or podium) or CFrame.new()
				local claim = podium:FindFirstChild(GAME.claim)
				table.insert(list, {
					podium = podium,
					number = podium.Name,
					plot = plot,
					spot = low and Vector3.new((low.X + high.X) / 2, high.Y, (low.Z + high.Z) / 2) or frame.Position,
					pivot = stand and frame or nil,
					claim = claim and (claim:FindFirstChild(GAME.claimHitbox, true) or Shape.root(claim)) or nil,
				})
			end
		end
		slotCache[plot] = { count = #children, at = os.clock(), list = list }
		return list
	end

	function World.nearestSlot(slots, position, reach)
		return (best(slots, function(slot)
			local away, above = flat(position, slot.spot), position.Y - slot.spot.Y
			return away < reach and above > -5 and above < 14 and -away or nil
		end))
	end

	-- wanted = množina klíčů druhů; bez ní vrátí všechny, i ty, které seznam nezná.
	function World.residents(plot, wanted)
		local slots, found = World.slots(plot), {}
		local function look(container)
			for _, child in container:GetChildren() do
				if child:IsA("Model") and child.Name ~= GAME.podiums then
					local species = Species.of(child)
					local known = species and (not wanted or wanted[species.key])
					local stranger = not species and not wanted
						and (type(child:GetAttribute(GAME.indexAttribute)) == "string"
							or child:FindFirstChildWhichIsA("AnimationController") ~= nil)
					if (known or stranger) and Shape.root(child) then
						local slot = World.nearestSlot(slots, child:GetPivot().Position, 6)
						if slot then
							table.insert(found, { model = child, species = species, slot = slot, plot = plot })
						end
					end
				elseif child:IsA("Folder") and child.Name ~= GAME.podiums then
					look(child)
				end
			end
		end
		look(plot)
		return found
	end

	function World.ownerScore(plot, player)
		local function belongs(name, value)
			return Text.hasAny(name, { "owner", "player", "userid" })
				and (value == player or value == player.Name or tostring(value) == tostring(player.UserId))
		end
		for name, value in plot:GetAttributes() do
			if belongs(name, value) then
				return 3, "vlastník v " .. name
			end
		end
		local score, reason = 0, nil
		for _, item in (plot:FindFirstChild(GAME.plotSign) or plot):GetDescendants() do
			if item:IsA("ValueBase") and belongs(item.Name, (item :: any).Value) then
				return 3, "vlastník v " .. item.Name
			elseif item:IsA("BillboardGui") and item.Enabled and player == LocalPlayer
				and Text.key(item.Name) == GAME.yourBase then
				return 3, "značka YourBase"
			elseif item:IsA("TextLabel") then
				local text = string.lower(Text.strip(item.Text))
				for _, name in { player.Name, player.DisplayName } do
					if string.sub(text, 1, #name) == string.lower(name)
						and string.find(string.sub(text, #name + 1) .. "'", "^['\226]") then
						score, reason = 2, "cedule se jménem"
					end
				end
			end
		end
		return score, reason
	end

	local homes = {}
	function World.homeOf(player)
		if player == LocalPlayer and World.mine then
			return World.mine
		end
		local cached = homes[player]
		if cached and os.clock() - cached.at < (cached.plot and 15 or 2) then
			return cached.plot
		end
		local plot = best(World.plots(), function(candidate)
			local points = World.ownerScore(candidate, player)
			return points > 0 and points or nil
		end)
		homes[player] = { plot = plot, at = os.clock() }
		return plot
	end

	function World.characterOf(player)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return root and character or nil, root
	end

	function World.findMine()
		if World.mine and World.mine.Parent and not World.guessed then
			return World.mine
		end
		World.mine, World.reason, World.guessed = nil, "nenalezena", false
		local _, root = World.characterOf(LocalPlayer)
		local top = 0
		for _, plot in World.plots() do
			local score, reason = World.ownerScore(plot, LocalPlayer)
			if score == 0 and root then
				local low, high = Shape.bounds(plot)
				local here = root.Position
				if low and here.X > low.X and here.X < high.X and here.Z > low.Z and here.Z < high.Z then
					score, reason = 1, "stojíš v ní (odhad)"
				end
			end
			if score > top then
				top, World.mine, World.reason, World.guessed = score, plot, reason, score == 1
			end
		end
		return World.mine
	end

	local function isPlayer(model)
		return Players:GetPlayerFromCharacter(model) ~= nil
	end

	-- Volný model u zloděje: hra ho může jen posouvat za ním, bez svaru a mimo postavu.
	function World.looseNear(root)
		local function near(child)
			return child:IsA("Model") and (child:GetPivot().Position - root.Position).Magnitude < 9 and Species.of(child) or nil
		end
		for _, place in Workspace:GetChildren() do
			local inside = place:IsA("Folder") and place ~= visuals and place:GetChildren() or { place }
			for _, child in inside do
				local species = near(child)
				if species and not isPlayer(child) then
					return child, species
				end
			end
		end
		for _, plot in World.plots() do
			local slots = nil
			for _, child in plot:GetChildren() do
				local species = near(child)
				if species then
					slots = slots or World.slots(plot)
					if not World.nearestSlot(slots, child:GetPivot().Position, 3) then
						return child, species
					end
				end
			end
		end
		return nil
	end

	-- Co hráč nese. Druhá hodnota chybí, když model nejde poznat podle jména.
	function World.heldBy(player)
		local character, root = World.characterOf(player)
		if not character then
			return nil
		end
		local stealing = player:GetAttribute(GAME.stealingAttribute)
		stealing = stealing ~= nil and stealing ~= false and stealing ~= ""
		local unknown = nil
		for _, child in character:GetChildren() do
			if child:IsA("Model") then
				local species = Species.of(child)
				if species then
					return child, species, root, stealing
				elseif not child:IsA("Tool") and Shape.root(child) then
					unknown = child
				end
			end
		end
		local checked = { [character] = true, [Workspace] = true }
		for _, part in root:GetConnectedParts(true) do
			local model = part:FindFirstAncestorWhichIsA("Model")
			while model and not checked[model] do
				checked[model] = true
				if not isPlayer(model) then
					local species = Species.of(model)
					if species then
						return model, species, root, stealing
					elseif not unknown and not model:IsA("Tool") and not model:IsDescendantOf(character) then
						unknown = model
					end
				end
				model = model:FindFirstAncestorWhichIsA("Model")
			end
		end
		if stealing then
			local model, species = World.looseNear(root)
			if model then
				return model, species, root, stealing
			end
		end
		return unknown, nil, root, stealing
	end

	---------------------------------------------------------------- modely ze hry

	local Assets = { module = nil, seen = {}, origin = {}, shelfTried = {} }
	local shelf = Instance.new("Folder")

	local function usable(model)
		return model ~= nil and model.Parent ~= nil and Shape.root(model) ~= nil
	end

	function Assets.keep(species, model, origin)
		if typeof(model) == "Instance" and Shape.root(model) then
			species.model, species.origin = model, origin
			return true
		end
		return false
	end

	function Assets.fromFolders(species)
		if species.model and Shape.root(species.model) then
			return true
		end
		species.model = nil
		local cache, models = stored(GAME.assetCache), stored(GAME.models)
		for _, name in { species.index, species.name } do
			if Assets.keep(species, cache and cache:FindFirstChild(name), "AssetCache")
				or Assets.keep(species, models and models:FindFirstChild(name), "Models.Animals") then
				return true
			end
		end
		return false
	end

	local function shown(object)
		local place = object
		while place and not place:IsA("LayerCollector") do
			if place:IsA("GuiObject") and not place.Visible then
				return false
			end
			place = place.Parent
		end
		return place ~= nil and (place :: any).Enabled and object.AbsoluteSize.X > 4
	end

	-- Otevřený Index: seznam karet, ze kterých jdou modely zkopírovat.
	function Assets.openShelf()
		local gui = PlayerGui:FindFirstChild(GAME.indexGui)
		if not gui or not gui.Enabled then
			return nil
		end
		local winner, most = nil, 3
		local function look(place)
			for _, child in place:GetChildren() do
				breathe()
				if child:IsA("ScrollingFrame") then
					if shown(child) and #child:GetChildren() > most then
						winner, most = child, #child:GetChildren()
					end
				elseif not child:IsA("ViewportFrame") and not (child:IsA("GuiObject") and not child.Visible) then
					look(child)
				end
			end
		end
		look(gui)
		return winner
	end

	local function cardSpecies(viewport)
		local card = viewport.Parent
		for _ = 1, 3 do
			local items = card and card:IsA("GuiObject") and card:GetDescendants() or {}
			if #items == 0 or #items > 60 then
				return nil
			end
			for _, item in items do
				local species = item:IsA("TextLabel") and Species.byKey[Text.key(Text.strip(item.Text))]
				if species then
					return species
				end
			end
			card = card.Parent
		end
		return nil
	end

	function Assets.takeCard(viewport)
		local model = nil
		for _, item in viewport:GetDescendants() do
			if item:IsA("Model") and not item:IsA("WorldModel") then
				model = item
				break
			end
		end
		if not usable(model) or Species.mutationOf(model) then
			return
		end
		local species = cardSpecies(viewport) or Species.of(model)
		if not species or usable(Assets.seen[species]) then
			return
		end
		-- Neobjevení brainroti jsou v Indexu jen černé siluety, z těch model nejde vzít.
		species.shadow = true
		for _, part in Shape.body(model) do
			if part.Color ~= BLACK then
				species.shadow = nil
				local copy = copyOf(model)
				if copy then
					copy.Parent = shelf
					Assets.seen[species] = copy
					Assets.origin[species] = model:IsDescendantOf(ReplicatedStorage) and "rs" or "gui"
				end
				return
			end
		end
	end

	-- Najde v otevřeném Indexu kartu, doroluje k ní a počká, až hra její model načte.
	-- quick = nelistovat, stačí karta, která už v seznamu je.
	function Assets.fromIndex(species, quick)
		if usable(Assets.seen[species]) then
			return Assets.keep(species, copyOf(Assets.seen[species]), "Index")
		end
		local list = Assets.openShelf()
		local offset, labels = 0, nil
		while list and alive and shown(list) do
			labels = {}
			for _, item in list:GetDescendants() do
				breathe()
				if item:IsA("TextLabel") then
					local found = Species.byKey[Text.key(Text.strip(item.Text))]
					if found == species then
						labels[1] = item
						break
					end
				end
			end
			local label = labels[1]
			if label then
				local middleOfList = list.AbsolutePosition.Y + list.AbsoluteWindowSize.Y / 2
				list.CanvasPosition = Vector2.new(0, math.max(list.CanvasPosition.Y + label.AbsolutePosition.Y - middleOfList, 0))
				for try = 1, 14 do
					task.wait(0.4)
					if Assets.fromFolders(species) then
						return true
					end
					local card = label.Parent
					for _ = 1, 4 do
						local viewport = try > 2 and card and card ~= list and card:FindFirstChildWhichIsA("ViewportFrame", true)
						if viewport then
							pcall(Assets.takeCard, viewport)
							break
						end
						card = card and card.Parent
					end
					if usable(Assets.seen[species]) then
						return Assets.keep(species, copyOf(Assets.seen[species]), "Index")
					end
				end
				return false
			end
			local bottom = math.max(list.AbsoluteCanvasSize.Y - list.AbsoluteWindowSize.Y, 0)
			if quick or offset >= bottom then
				return false
			end
			offset = math.min(offset + math.max(list.AbsoluteWindowSize.Y, 60) * 0.85, bottom)
			list.CanvasPosition = Vector2.new(0, offset)
			task.wait(0.4)
		end
		return false
	end

	function Assets.fromWorld(species)
		for _, plain in { true, false } do
			for _, plot in World.plots() do
				for _, item in World.residents(plot, { [species.key] = true }) do
					if not (plain and Species.mutationOf(item.model)) and not Assets.isCovered(item.model) then
						return Assets.keep(species, copyOf(item.model), "svět")
					end
				end
			end
		end
		return false
	end

	-- Pořadí: funkce hry, složky hry, otevřený Index, živý kus z některé základny.
	function Assets.acquire(species, seconds, quiet)
		while species.fetching do
			task.wait(0.1)
		end
		if species.model and Shape.root(species.model) then
			return true
		end
		species.fetching = true
		local ok, result = pcall(function()
			local getModel = Assets.module and Assets.module.getModel
			local deadline = os.clock() + seconds
			while alive and type(getModel) == "function" do
				for _, name in { species.index, species.name } do
					local model = within(5, function()
						return getModel(name)
					end)
					if Assets.keep(species, model, "getModel") then
						return true
					end
				end
				if Assets.fromFolders(species) or os.clock() > deadline then
					break
				end
				task.wait(0.3)
			end
			return Assets.fromFolders(species) or not quiet and (Assets.fromIndex(species) or Assets.fromWorld(species))
		end)
		species.fetching = false
		if not ok then
			Report.facts["Chyba modelu"] = tostring(result)
		end
		return ok and result == true
	end

	---------------------------------------------------------------- velikost podle skutečných kusů

	local Scale = { templateSizes = setmetatable({}, { __mode = "k" }) }

	local function agreement(numbers)
		if #numbers == 0 then
			return nil, 0
		end
		local center, count = middle(numbers), 0
		for _, number in numbers do
			count += math.abs(number / center - 1) < 0.08 and 1 or 0
		end
		return center, count / #numbers
	end

	function Scale.templateOf(species, origin)
		if species.origin == origin and species.model and Shape.root(species.model) then
			return species.model
		end
		return origin == "Index" and usable(Assets.seen[species]) and Assets.seen[species] or nil
	end

	-- Vrátí násobek, kterým se má kopie zvětšit, aby byla velká jako skutečná v základně.
	function Scale.of(species, model)
		local sizes = Shape.sizes(model)
		local learned = Memory.sizes[species.index]
		local same = learned and Shape.ratio(learned, sizes)
		if same then
			return math.abs(same - 1) < 0.07 and 1 or same, "změřená u stejného"
		end
		local origin = species.origin
		local rule = origin == "Index" and Assets.origin[species] or origin
		local raw, unscaled = {}, {}
		for _, sample in World.samples do
			local template = Scale.templateOf(sample.species, origin)
			if template and (origin ~= "Index" or Assets.origin[sample.species] == Assets.origin[species]) then
				Scale.templateSizes[template] = Scale.templateSizes[template] or Shape.sizes(template)
				local ratio = Shape.ratio(sample.sizes, Scale.templateSizes[template])
				if ratio then
					table.insert(raw, ratio)
					table.insert(unscaled, ratio * (template:IsA("Model") and template:GetScale() or 1))
				end
			end
		end
		local kept, keptShare = agreement(raw)
		local base, baseShare = agreement(unscaled)
		if #raw > 1 and math.max(keptShare, baseShare) >= 0.6 then
			Memory.scale[rule] = keptShare >= baseShare and { kept = true, k = kept } or { kept = false, k = base }
		elseif #raw == 1 and not Memory.scale[rule] then
			if math.abs(kept - 1) < 0.08 then
				return 1, "podle jednoho dalšího"
			elseif math.abs(base - 1) < 0.08 then
				return 1 / model:GetScale(), "podle jednoho dalšího"
			end
		end
		local known = Memory.scale[rule]
		if known and tonumber(known.k) then
			return known.kept and known.k or known.k / model:GetScale(), "podle ostatních, vzorků " .. #raw
		end
		if rule == "gui" then
			local longest = {}
			for seenSpecies, template in Assets.seen do
				if Assets.origin[seenSpecies] == "gui" and template:IsA("Model") and #longest < 80 then
					local size = template:GetExtentsSize()
					table.insert(longest, math.max(size.X, size.Y, size.Z))
				end
			end
			if #longest > 9 and middle(longest, 0.8) / middle(longest, 0.2) < 1.3 then
				return 1 / model:GetScale(), "Index je zmenšuje, vráceno zpět"
			end
		end
		return 1, "původní ze hry"
	end

	-- Modely v Indexu můžou být zmenšené. Pozná se to podle druhu, který je v Indexu i živě ve světě.
	function Scale.calibrate(species)
		if species.origin ~= "Index" or Memory.sizes[species.index] or Memory.scale[Assets.origin[species] or ""] then
			return
		end
		for _, sample in World.samples do
			if usable(Assets.seen[sample.species]) then
				return
			end
		end
		local tried = {}
		for _, sample in World.samples do
			if not tried[sample.species] and #tried < 3 then
				tried[sample.species] = true
				table.insert(tried, sample.species)
				if Assets.fromIndex(sample.species, true) then
					return
				end
			end
		end
	end

	-- Projde všechny základny a zapamatuje si, jak velcí a jak otočení stojí skuteční brainroti.
	function World.survey()
		local samples = {}
		for _, plot in World.plots() do
			if lite then
				task.wait(0.1)
			end
			for _, item in World.residents(plot) do
				breathe()
				if item.species then
					local sizes = Shape.sizes(item.model)
					local root = Shape.root(item.model)
					Memory.sizes[item.species.index] = Shape.biggest(sizes)
					Memory.animation[item.species.index] = Assets.playing(item.model) or Memory.animation[item.species.index]
					table.insert(samples, {
						species = item.species,
						sizes = sizes,
						offset = item.slot.pivot and root and root.Anchored
							and item.slot.pivot:ToObjectSpace(item.model:GetPivot()) or nil,
					})
				end
			end
		end
		World.samples, World.surveyedAt = samples, os.clock()
		Report.facts["Skutečných ve světě"] = #samples
	end

	local function nearly(a, b)
		local _, turn = a.Rotation:ToObjectSpace(b.Rotation):ToAxisAngle()
		return (a.Position - b.Position).Magnitude < 0.15 and math.abs(turn) < 0.15
	end

	-- Kam hra staví tenhle druh vůči bodu Spawn na podstavci. Bez dost vzorků vrátí nil.
	function World.standing(species)
		local offsets, own, common, most = {}, nil, nil, 0
		for _, sample in World.samples do
			local offset = sample.offset
			if offset and Vector3.new(offset.X, 0, offset.Z).Magnitude < 2 then
				table.insert(offsets, offset)
				own = sample.species == species and offset or own
			end
		end
		for _, offset in offsets do
			local count = 0
			for _, other in offsets do
				count += nearly(offset, other) and 1 or 0
			end
			if count > most then
				common, most = offset, count
			end
		end
		Report.facts["Postoj"] = string.format("vzorků %d, shodných %d%s", #offsets, most, own and ", stejný druh je ve světě" or "")
		return own or (most > 2 and most >= #offsets * 0.6 and common or nil)
	end

	---------------------------------------------------------------- hotová kopie cílového modelu

	function Assets.playing(model)
		local animator = model:FindFirstChildWhichIsA("Animator", true)
		local track = best(animator and animator:GetPlayingAnimationTracks() or {}, function(item)
			if not item.Animation or item.Animation.AnimationId == "" then
				return nil
			end
			return (Text.hasAny(item.Name .. item.Animation.Name, { "idle" }) and 2 or 0) + (item.Looped and 1 or 0)
		end)
		return track and { id = track.Animation.AnimationId, speed = track.Speed } or nil
	end

	function Assets.prepare(species)
		local copy = copyOf(species.model)
		if copy and not copy:IsA("Model") then
			local wrap = Instance.new("Model")
			copy.Parent = wrap
			copy = wrap
		end
		local root = copy and Shape.root(copy)
		if not root then
			return nil
		end
		copy.Name = species.name
		for _, item in copy:GetDescendants() do
			if string.sub(item.Name, 1, #GAME.traitPrefix) == GAME.traitPrefix or item:IsA("LuaSourceContainer")
				or item:IsA("ProximityPrompt") or item:IsA("BillboardGui")
				or item:IsA("SurfaceGui") and item:FindFirstChild("Rarity", true) then
				item:Destroy()
			elseif item:IsA("BasePart") then
				item.Anchored, item.CanCollide, item.CanTouch, item.CanQuery = true, false, false, false
				item.LocalTransparencyModifier = 0
			elseif item:IsA("Decal") then
				item.LocalTransparencyModifier = 0
			elseif item:IsA("Humanoid") then
				item.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			end
		end
		-- Kořen drží na místě, díly na kloubech musí být volné, jinak by se animace neukázala.
		local joined = {}
		local function join(a, b)
			if a and b then
				joined[a], joined[b] = joined[a] or {}, joined[b] or {}
				table.insert(joined[a], b)
				table.insert(joined[b], a)
			end
		end
		for _, joint in copy:GetDescendants() do
			if joint:IsA("JointInstance") or joint:IsA("WeldConstraint") then
				join(joint.Part0, joint.Part1)
			elseif (joint:IsA("RigidConstraint") or joint:IsA("AnimationConstraint")) and joint.Attachment0 and joint.Attachment1 then
				join(joint.Attachment0:FindFirstAncestorWhichIsA("BasePart"), joint.Attachment1:FindFirstAncestorWhichIsA("BasePart"))
			end
		end
		local reached, queue = { [root] = true }, { root }
		while #queue > 0 do
			for _, part in joined[table.remove(queue)] or {} do
				if not reached[part] and part:IsDescendantOf(copy) then
					reached[part] = true
					part.Anchored = false
					table.insert(queue, part)
				end
			end
		end
		return copy
	end

	-- Hotová předloha ve správné velikosti; jednotlivé proměny z ní dělají kopie.
	function Assets.template(species)
		if species.template and Shape.root(species.template) then
			return species.template
		end
		if not Assets.acquire(species, 10) then
			return nil
		end
		local model = Assets.prepare(species)
		if not model then
			return nil
		end
		Scale.calibrate(species)
		local factor, reason = Scale.of(species, model)
		if math.abs(factor - 1) > 0.05 then
			model:ScaleTo(model:GetScale() * factor)
		end
		Report.facts["Model"] = species.name .. ", původ " .. tostring(species.origin)
		Report.facts["Velikost"] = string.format("%.2f× předlohy, %s", factor, reason)
		species.template = model
		return model
	end

	function Assets.animate(model, species)
		local id, speed = nil, 1
		local folder = stored(GAME.animations)
		for _, place in {
			folder and folder:FindFirstChild(species.index) or false,
			folder and folder:FindFirstChild(species.name) or false,
			species.model or false,
		} do
			local animation = place and (place:IsA("Animation") and place or place:FindFirstChild(GAME.idle, true))
			if animation and animation:IsA("Animation") and animation.AnimationId ~= "" then
				id = animation.AnimationId
				break
			end
		end
		local learned = Memory.animation[species.index]
		if not id and learned then
			id, speed = learned.id, learned.speed and learned.speed > 0 and learned.speed or 1
		end
		if not id then
			Report.facts["Animace"] = species.name .. ": hra žádnou Idle nemá"
			return nil
		end
		local animator = model:FindFirstChildWhichIsA("Animator", true)
		if not animator then
			local controller = model:FindFirstChildWhichIsA("AnimationController", true)
				or model:FindFirstChildWhichIsA("Humanoid", true)
			if not controller then
				controller = Instance.new("AnimationController")
				controller.Parent = model
			end
			animator = Instance.new("Animator")
			animator.Parent = controller
		end
		local animation = Instance.new("Animation")
		animation.AnimationId = id
		local ok, track = pcall(function()
			local loaded = animator:LoadAnimation(animation)
			loaded.Looped = true
			loaded.Priority = Enum.AnimationPriority.Idle
			loaded:Play()
			loaded:AdjustSpeed(speed)
			return loaded
		end)
		Report.facts["Animace"] = species.name .. ": " .. (ok and id or tostring(track))
		return ok and track or nil
	end

	---------------------------------------------------------------- přepsané vlastnosti, které jdou vrátit zpátky

	-- Pin drží na objektu ze hry upravenou hodnotu. Když ji hra přepíše, spočítá se znovu z té nové.
	local Pin = {}
	Pin.__index = Pin

	function Pin.new(object, property, compute)
		local self = setmetatable({ object = object, property = property, compute = compute }, Pin)
		self:apply()
		self.link = object:GetPropertyChangedSignal(property):Connect(function()
			self:apply()
		end)
		return self
	end

	function Pin:apply()
		local current = self.object[self.property]
		if self.active and current == self.shown then
			return
		end
		self.changedAt = self.active and os.clock() or nil
		self.active, self.original = true, current
		self:refresh()
	end

	function Pin:refresh()
		local value = self.compute(self.original)
		self.shown = value
		if self.object[self.property] ~= value then
			self.object[self.property] = value
		end
	end

	function Pin:release()
		self.link:Disconnect()
		if self.object[self.property] == self.shown and self.shown ~= self.original then
			self.object[self.property] = self.original
		end
	end

	local function releaseAll(list)
		for place = #list, 1, -1 do
			pcall(list[place].release, list[place])
			list[place] = nil
		end
	end

	---------------------------------------------------------------- barvy vzácnosti

	local Style = { gradients = {}, colors = {} }

	function Style.load()
		for name, info in gameModule(GAME.rarityData) or {} do
			for _, value in type(info) == "table" and info or {} do
				if typeof(value) == "Color3" then
					Style.colors[Text.key(name)] = value
				end
			end
		end
	end

	local function stripes(outer, inner)
		local points = {}
		for _, point in { { 0, outer }, { 0.249, outer }, { 0.25, inner }, { 0.75, inner }, { 0.751, outer }, { 1, outer } } do
			table.insert(points, ColorSequenceKeypoint.new(point[1], point[2]))
		end
		return ColorSequence.new(points)
	end

	local RAINBOW = ColorSequence.new({
		ColorSequenceKeypoint.new(0, rgb(255, 80, 80)),
		ColorSequenceKeypoint.new(1 / 3, rgb(255, 234, 0)),
		ColorSequenceKeypoint.new(2 / 3, rgb(0, 170, 255)),
		ColorSequenceKeypoint.new(1, rgb(187, 187, 255)),
	})

	-- Obarví štítek se vzácností jako hra. Když někde ve světě stojí stejná vzácnost, vezme vzhled přímo z ní.
	function Style.paint(label, species, like, undo)
		for _, item in label:GetDescendants() do
			if item:IsA("UIGradient") then
				table.insert(undo, Pin.new(item, "Enabled", function()
					return false
				end))
			end
		end
		local stroke = label:FindFirstChildWhichIsA("UIStroke")
		local function set(object, property, value)
			table.insert(undo, Pin.new(object, property, function()
				return value
			end))
		end
		local function addGradient(parent, gradient, source)
			gradient.Enabled = true
			gradient.Parent = parent
			table.insert(Style.gradients, { to = gradient, from = source })
			table.insert(undo, {
				release = function()
					gradient:Destroy()
				end,
			})
		end
		local style = species.style
		local likeGradient = like and like:FindFirstChildWhichIsA("UIGradient")
		if like and (likeGradient or not (style.stripe or style.rainbow)) then
			local likeStroke = like:FindFirstChildWhichIsA("UIStroke")
			set(label, "TextColor3", like.TextColor3)
			if likeGradient then
				addGradient(label, likeGradient:Clone(), likeGradient)
			end
			if stroke and likeStroke then
				set(stroke, "Color", likeStroke.Color)
				local edge = likeStroke:FindFirstChildWhichIsA("UIGradient")
				if edge then
					addGradient(stroke, edge:Clone(), edge)
				end
			end
			Report.facts["Barva vzácnosti"] = "ze hry"
			return
		end
		local function gradient(colors, turn)
			local made = Instance.new("UIGradient")
			made.Color, made.Rotation = colors, turn
			return made
		end
		if style.stripe then
			set(label, "TextColor3", WHITE)
			addGradient(label, gradient(stripes(style.color, style.stripe), 90))
			if stroke then
				set(stroke, "Color", WHITE)
				addGradient(stroke, gradient(stripes(style.stripe, style.color), 90))
			end
		elseif style.rainbow then
			set(label, "TextColor3", WHITE)
			addGradient(label, gradient(RAINBOW, 0))
			if stroke then
				set(stroke, "Color", BLACK)
			end
		else
			set(label, "TextColor3", Style.colors[Text.key(species.rarity or "")] or style.color)
			if stroke then
				set(stroke, "Color", BLACK)
			end
		end
		Report.facts["Barva vzácnosti"] = "podle tabulky"
	end

	function Style.step(now, frame)
		for place = #Style.gradients, 1, -1 do
			local item = Style.gradients[place]
			local to, from = item.to, item.from
			if not to.Parent then
				table.remove(Style.gradients, place)
			else
				local live = from and from.Parent and from.Enabled
				if live and (from.Offset ~= item.was or not item.at) then
					item.was, item.at = from.Offset, now
				end
				if live and now - item.at < 1.5 then
					to.Offset, to.Rotation = from.Offset, from.Rotation
					if frame % 12 == 0 then
						to.Color = from.Color
					end
				else
					local upright = math.abs(math.sin(math.rad(to.Rotation))) > 0.7
					local at = (now * 0.6) % 2 - 1
					to.Offset = Vector2.new(upright and 0 or at, upright and at or 0)
				end
			end
		end
	end

	---------------------------------------------------------------- texty nad hlavou

	-- Stav hlídání: běžící proměny, kdo co nese a kde co naposledy stálo.
	local Tracker = {
		morphs = {},
		holds = {},
		claimed = {},
		seen = setmetatable({}, { __mode = "k" }),
		past = {},
		touched = nil,
		dirty = true,
		nextAt = 0,
	}

	function Assets.isCovered(model)
		return Tracker.claimed[model] ~= nil
	end

	local Tags = { roles = setmetatable({}, { __mode = "k" }), taken = setmetatable({}, { __mode = "k" }) }

	-- Co je který popisek: podle jména ze hry, jinak podle toho, co v něm stojí.
	function Tags.read(gui)
		local cached = Tags.roles[gui]
		if cached and (cached.title or os.clock() - cached.at < 1) then
			return cached
		end
		local roles = { at = os.clock() }
		for _, item in gui:GetDescendants() do
			if item:IsA("TextLabel") then
				local text = Text.strip(item.Text)
				local role = GAME.labels[item.Name]
					or Species.byKey[Text.key(text)] and "title"
					or rarityOf(text) and "rarity"
					or string.find(text, "/s", 1, true) and "income"
					or string.find(text, MONEY) and "price"
				if role and not roles[role] then
					roles[role] = item
				end
			elseif item.Name == GAME.traitsBox and item:IsA("GuiObject") then
				roles.traits = roles.traits or item
			end
		end
		Tags.roles[gui] = roles
		return roles
	end

	function Tags.isOverhead(gui)
		local roles = Tags.read(gui)
		return roles.title ~= nil and (roles.rarity ~= nil or roles.income ~= nil), roles
	end

	-- Původní text i u nápisu, který už je přepsaný.
	function Tags.textOf(gui, role)
		local tag = Tags.taken[gui]
		local pin = tag and tag.byRole[role]
		if pin then
			return pin.original
		end
		local label = Tags.read(gui)[role]
		return label and label.Text or ""
	end

	function Tags.anchorOf(gui)
		local tag = Tags.taken[gui]
		return tag and tag.anchor or gui.Adornee or gui.Parent
	end

	local function eachGui(root, action)
		for _, item in root:GetDescendants() do
			if item:IsA("BillboardGui") or item:IsA("SurfaceGui") then
				action(item)
			end
		end
	end

	-- Všechny nápisy z podstavců daných základen a ze složky Debris.
	function Tags.around(roots)
		local list = {}
		local function add(gui)
			if Tags.isOverhead(gui) then
				local anchor = Tags.anchorOf(gui)
				local frame = anchor and Shape.frame(anchor)
				if frame then
					table.insert(list, { gui = gui, position = frame.Position, title = Text.key(Text.strip(Tags.textOf(gui, "title"))) })
				end
			end
		end
		for _, root in roots do
			eachGui(root, add)
		end
		local debris = Workspace:FindFirstChild(GAME.debris)
		for _, child in debris and debris:GetChildren() or {} do
			if child:IsA("BasePart") then
				local gui = child:FindFirstChildWhichIsA("SurfaceGui", true) or child:FindFirstChildWhichIsA("BillboardGui", true)
				if gui then
					add(gui)
				end
			elseif child:IsA("Model") or child:IsA("Folder") then
				eachGui(child, add)
			end
		end
		for _, child in PlayerGui:GetChildren() do
			if child:IsA("BillboardGui") then
				add(child)
			end
		end
		return list
	end

	function Tags.isTitleOf(title, species)
		return title == species.key or title == species.nameKey
	end

	function Tags.belongs(entry, position)
		local above = entry.position.Y - position.Y
		return flat(entry.position, position) < 5 and above > -4 and above < 45
	end

	-- Štítek stejné vzácnosti u skutečného brainrota, aby se dal okopírovat jeho vzhled.
	function Tags.sample(species, list)
		if not species.rarity or species.style.name == "Secret" then
			return nil
		end
		local plain = nil
		for _, entry in list do
			local label = not Tags.taken[entry.gui] and Tags.read(entry.gui).rarity
			if label and Text.key(Text.strip(label.Text)) == Text.key(species.rarity) then
				if label:FindFirstChildWhichIsA("UIGradient") then
					return label
				end
				plain = plain or label
			end
		end
		return plain
	end

	local Tag = {}
	Tag.__index = Tag

	-- Přepíše skutečný nápis ze hry a pověsí ho na vlastní úchyt, aby šel zvednout nad vyšší model.
	function Tag.new(gui, skin, list)
		local morph = skin.morph
		local from, to = morph.from, morph.to
		local roles = Tags.read(gui)
		local self = setmetatable({ gui = gui, skin = skin, byRole = {}, undo = {}, hidden = {}, lift = skin.lift }, Tag)
		self.anchor = gui.Adornee or gui.Parent
		Tags.taken[gui] = self

		local function pin(role, property, compute)
			local made = Pin.new(roles[role], property, compute)
			table.insert(self.undo, made)
			if property == "Text" then
				self.byRole[role] = made
			else
				table.insert(self.hidden, made)
			end
		end
		local function hide(role)
			if roles[role] then
				pin(role, "Visible", function()
					return false
				end)
			end
		end
		pin("title", "Text", function(text)
			local renamed = Text.rename(text, from, to)
			if renamed == text and text ~= to.name then
				Tracker.dirty = true
			end
			return renamed
		end)
		local function rewrite(role, known, compute)
			if roles[role] and known then
				pin(role, "Text", function(text)
					return self:isOurs() and compute(text) or text
				end)
			else
				-- O úplném nováčkovi čísla nemáme, radši nic než čísla po původním.
				hide(role)
			end
		end
		rewrite("income", to.income, function(text)
			morph.realIncome = Text.moneyIn(Text.strip(text)) or morph.realIncome
			return Text.money(text, to.income)
		end)
		rewrite("price", to.price, function(text)
			return Text.money(text, to.price)
		end)
		if roles.rarity and to.rarity then
			local like = morph.like
			like = like and like.Parent and Text.key(Text.strip(like.Text)) == Text.key(to.rarity) and like or Tags.sample(to, list)
			Style.paint(roles.rarity, to, like, self.undo)
		end
		rewrite("rarity", to.rarity, function(text)
			return rarityOf(Text.strip(text)) and to.rarity or text
		end)
		hide("mutation")
		hide("traits")

		local holder = Instance.new("Part")
		holder.Name, holder.Anchored, holder.Transparency = "Tag", true, 1
		holder.CanCollide, holder.CanTouch, holder.CanQuery, holder.CastShadow = false, false, false, false
		holder.Size = self.anchor:IsA("BasePart") and self.anchor.Size or Vector3.new(0.05, 0.05, 0.05)
		self.holder = holder
		self:follow(0)
		local hook: any = holder
		if self.anchor:IsA("Attachment") then
			hook = Instance.new("Attachment")
			hook.Parent = holder
		end
		holder.Parent = visuals
		table.insert(self.undo, Pin.new(gui, "Adornee", function(adornee)
			self.anchor = adornee or gui.Parent
			return hook
		end))
		return self
	end

	function Tag:isOurs()
		return Tags.isTitleOf(Text.key(Text.strip(self.byRole.title.original)), self.skin.morph.from)
	end

	function Tag:follow(delta)
		self.lift += (self.skin.lift - self.lift) * (1 - math.exp(-8 * delta))
		local frame = self.anchor and Shape.frame(self.anchor)
		if frame then
			local wanted = frame + Vector3.new(0, self.lift, 0)
			if wanted ~= self.at then
				self.at, self.holder.CFrame = wanted, wanted
			end
			if self.anchor:IsA("BasePart") and self.holder.Size ~= self.anchor.Size then
				self.holder.Size = self.anchor.Size
			end
		end
	end

	-- Hra nápisy recykluje: jakmile patří jinému brainrotovi nebo je jinde, vrátí se do původního stavu.
	function Tag:valid(position)
		if not self.gui:IsDescendantOf(game) or not self.anchor or not self.anchor.Parent or not self:isOurs() then
			return false
		end
		local frame = Shape.frame(self.anchor)
		return frame ~= nil and Tags.belongs({ position = frame.Position }, position)
	end

	function Tag:release()
		Tags.taken[self.gui] = nil
		if not self:isOurs() then
			-- Nápis už hra dala jinému a mutaci po něm schovala sama. Vrátit starou viditelnost by ukázalo cizí mutaci.
			for _, pin in self.hidden do
				if not pin.changedAt or os.clock() - pin.changedAt > 1 then
					pin.shown = nil
				end
			end
		end
		releaseAll(self.undo)
		self.holder:Destroy()
	end

	---------------------------------------------------------------- převlek jednoho skutečného modelu

	local Skin = {}
	Skin.__index = Skin

	local SWITCHED = { "ParticleEmitter", "Beam", "Trail", "Fire", "Smoke", "Sparkles", "Light", "Highlight", "SurfaceGui", "BillboardGui" }

	function Skin.new(morph, real, held)
		local anchor, offset = real.PrimaryPart, nil
		if anchor then
			offset = anchor.PivotOffset
		else
			-- Bez PrimaryPart se pivot modelu při nošení nehýbe, proto se drží jednoho dílu.
			anchor = Shape.root(real)
			if not anchor then
				return nil
			end
			offset = morph.pivots[anchor.Name] or anchor.CFrame:ToObjectSpace(real:GetPivot())
			morph.pivots[anchor.Name] = offset
		end
		local self = setmetatable({
			morph = morph,
			real = real,
			anchor = anchor,
			anchorOffset = offset,
			offset = morph.offset,
			faded = {},
			shadows = {},
			switched = {},
			links = {},
			tags = {},
			tops = { real = {}, model = {} },
			lift = 0,
			ghost = 0,
		}, Skin)

		self.model = morph.template:Clone()
		self.scale, self.ratio = self.model:GetScale(), 1
		self:findRuler()
		self:rescale()
		self.model:PivotTo(self:pivot() * self.offset)
		if held then
			self:settle()
		end
		self.measureReal = Shape.gauge(real)
		self.measureModel = Shape.gauge(self.model)
		self.parts = Shape.numbered(real)

		local function adopt(item)
			if item:IsA("Sound") then
				task.defer(morph.swapVoice, morph, item)
			elseif item:IsA("ProximityPrompt") then
				morph:dressPrompt(item, self.switched)
			else
				self:hide(item)
			end
		end
		for _, item in real:GetDescendants() do
			adopt(item)
		end
		table.insert(self.links, real.DescendantAdded:Connect(function(item)
			adopt(item)
			self.reread = true
		end))
		self:follow(0)
		self.model.Parent = visuals
		self.track = Assets.animate(self.model, morph.to)
		return self
	end

	-- Pravítko je největší díl skutečného modelu. Když ho hra při pokládání nafoukne nebo při nošení zmenší, nový jde s ním.
	function Skin:findRuler()
		self.ruler = best(Shape.body(self.real), function(part)
			local size, known = part.Size.Magnitude, self.morph.sizes[part.Name]
			return known and size > 0.05 and size or nil
		end)
		self.rulerSize = self.ruler and self.morph.sizes[self.ruler.Name][2]
	end

	function Skin:rescale()
		local ratio = self.ruler and self.ruler.Size.Magnitude / self.rulerSize or 1
		if ratio > 0.01 and math.abs(ratio / self.ratio - 1) > 0.02 then
			self.ratio = math.abs(ratio - 1) < 0.03 and 1 or ratio
			self.model:ScaleTo(self.scale * self.ratio)
			self.reread = true
		end
	end

	-- Ve stoje stačí stejný pivot (chodidla). Když ho hra nese naležato, větší model by visel jen na jednu stranu,
	-- proto se zarovná na střed a spodek toho skutečného.
	function Skin:settle()
		local pivot = self:pivot()
		local axis = pivot:VectorToWorldSpace(self.morph.up)
		if axis.Y > 0.7 then
			return
		end
		local low, high = Shape.bounds(self.real)
		local lowNew, highNew = Shape.bounds(self.model)
		if not low or not lowNew then
			return
		end
		local move = axis * ((low + high) / 2 - (lowNew + highNew) / 2):Dot(axis)
		move += Vector3.new(0, low.Y - (lowNew.Y + move.Y), 0)
		self.offset = CFrame.new(pivot:VectorToObjectSpace(move)) * self.offset
	end

	function Skin:hide(item)
		if item:IsA("BasePart") or item:IsA("Decal") then
			item.LocalTransparencyModifier = 1
			table.insert(self.faded, item)
			if item:IsA("BasePart") and item.CastShadow then
				-- Takhle schovaný díl by jinak pořád vrhal stín.
				item.CastShadow = false
				table.insert(self.shadows, item)
			end
			return
		end
		for _, class in SWITCHED do
			if item:IsA(class) then
				if item:IsA("LayerCollector") and Tags.isOverhead(item) then
					return
				end
				table.insert(self.switched, Pin.new(item, "Enabled", function()
					return false
				end))
				return
			end
		end
	end

	function Skin:pivot()
		return self.anchor.CFrame * self.anchorOffset
	end

	function Skin:follow(delta)
		self:rescale()
		local pivot = self:pivot()
		if pivot ~= self.lastPivot then
			self.lastPivot = pivot
			self.model:PivotTo(pivot * self.offset)
		end
		for _, item in self.faded do
			-- Kamera hry tohle u vlastní postavy přepisuje, proto se to hlídá každý snímek.
			if item.LocalTransparencyModifier ~= 1 then
				item.LocalTransparencyModifier = 1
			end
		end
		for _, tag in self.tags do
			tag:follow(delta)
		end
	end

	-- Jak moc hra skutečný model zprůhlednila (kradený kus v základně je „duch“).
	function Skin.ghostOf(parts, solid)
		local sum, count = 0, 0
		for id, part in parts do
			local base = solid[id]
			if base and base < 0.95 and part.Parent then
				sum += math.clamp((part.Transparency - base) / (1 - base), 0, 1)
				count += 1
			end
		end
		return count > 0 and sum / count or 0
	end

	local function highest(tops, value, now)
		-- Nejvyšší bod za poslední celé 4 s animace, aby nápis neposkakoval.
		if not value then
			return
		end
		if not tops.since or now - tops.since > 4 then
			tops.before, tops.current, tops.since = tops.current, value, now
		end
		tops.current = math.max(tops.current, value)
	end

	function Skin:update(now, list, others)
		if self.reread then
			self.reread, self.parts, self.measureReal = nil, Shape.numbered(self.real), Shape.gauge(self.real)
			self.measureModel = Shape.gauge(self.model)
			self:findRuler()
		end
		local ghost = Skin.ghostOf(self.parts, self.morph.solid)
		ghost = ghost < 0.03 and 0 or ghost
		if math.abs(ghost - self.ghost) > 0.01 then
			self.ghost = ghost
			for _, item in self.model:GetDescendants() do
				if item:IsA("BasePart") or item:IsA("Decal") then
					item.LocalTransparencyModifier = ghost
				end
			end
		end

		-- Převlek je tu ještě na místě z minulého snímku, proto se jeho výška měří od něj.
		local position, placed = self:pivot().Position, self.lastPivot.Position
		highest(self.tops.real, (self.measureReal() or position.Y) - position.Y, now)
		highest(self.tops.model, (self.measureModel() or placed.Y) - placed.Y, now)

		local real, model = self.tops.real, self.tops.model
		self.lift = math.max(model.current or 0, model.before or -math.huge) - math.max(real.current or 0, real.before or -math.huge)
		for gui, tag in self.tags do
			if not tag:valid(position) then
				tag:release()
				self.tags[gui] = nil
			end
		end
		for _, entry in list do
			if not Tags.taken[entry.gui] and Tags.isTitleOf(entry.title, self.morph.from) and Tags.belongs(entry, position) then
				local away, ours = flat(entry.position, position), true
				for _, other in others do
					if other ~= self.real and other.Parent and flat(entry.position, other:GetPivot().Position) < away - 0.5 then
						ours = false
						break
					end
				end
				if ours then
					self.tags[entry.gui] = Tag.new(entry.gui, self, list)
					Report.facts["Nápis"] = entry.gui:GetFullName()
				end
			end
		end
	end

	function Skin:destroy()
		for _, link in self.links do
			link:Disconnect()
		end
		for _, tag in self.tags do
			tag:release()
		end
		self.tags = {}
		releaseAll(self.switched)
		for _, item in self.faded do
			item.LocalTransparencyModifier = 0
		end
		for _, part in self.shadows do
			part.CastShadow = true
		end
		self.model:Destroy()
	end

	---------------------------------------------------------------- proměna: jeden brainrot a jeho cesta světem

	local Morph = {}
	Morph.__index = Morph

	function Morph:isHot()
		return self.hold ~= nil or os.clock() - self.hotAt < 5
	end

	-- Hlas původního brainrota nahradí hlasem nového.
	function Morph:swapVoice(sound)
		local old, new = self.voiceFrom, self.voiceTo
		if not old or not sound.Playing or sound.SoundId ~= old.SoundId then
			return
		end
		if new then
			sound.SoundId, sound.PlaybackSpeed = new.SoundId, new.PlaybackSpeed
			sound.TimePosition = 0
			sound:Play()
		else
			sound:Stop()
		end
	end

	-- Prompty a cash cedule na podstavci, kde brainrot právě stojí.
	function Morph:dressPodium(slot)
		if self.podium ~= (slot and slot.podium) then
			releaseAll(self.podiumPins)
			self.podium, self.podiumDone = slot and slot.podium or nil, {}
		end
		if not slot then
			return
		end
		for _, item in slot.podium:GetDescendants() do
			if not self.podiumDone[item] then
				if item:IsA("ProximityPrompt") then
					self.podiumDone[item] = true
					self:dressPrompt(item, self.podiumPins)
				elseif item:IsA("TextLabel") then
					self:dressCash(item)
				end
			end
		end
		local debris = Workspace:FindFirstChild(GAME.debris)
		local claim = slot.claim and slot.claim.Position or slot.spot
		for _, child in debris and debris:GetChildren() or {} do
			local gui = not self.podiumDone[child] and child:IsA("BasePart") and flat(child.Position, claim) < 5
				and (child:FindFirstChildWhichIsA("SurfaceGui") or child:FindFirstChildWhichIsA("BillboardGui"))
			if gui and not Tags.isOverhead(gui) then
				self.podiumDone[child] = true
				for _, item in gui:GetDescendants() do
					if item:IsA("TextLabel") then
						self:dressCash(item)
					end
				end
			end
		end
	end

	function Morph:dressPrompt(prompt, pins)
		local from, to = self.from, self.to
		table.insert(pins, Pin.new(prompt, "ObjectText", function(text)
			return Text.rename(text, from, to)
		end))
		table.insert(pins, Pin.new(prompt, "ActionText", function(text)
			local amount = Text.moneyIn(text)
			if amount and to.price then
				-- Prodej je za polovinu ceny; poměr se bere ze skutečného promptu.
				local share = from.price and from.price > 0 and amount / from.price or 0.5
				return Text.money(text, to.price * (share > 0.35 and share < 0.65 and 0.5 or share))
			end
			return Text.rename(text, from, to)
		end))
	end

	function Morph:dressCash(label)
		local text = Text.strip(label.Text)
		if not string.find(text, MONEY) or string.find(text, "/s", 1, true) or Tags.read(label).title then
			return
		end
		local gui = label:FindFirstAncestorWhichIsA("LayerCollector")
		if not gui or Tags.isOverhead(gui) then
			return
		end
		self.podiumDone[label] = true
		table.insert(self.podiumPins, Pin.new(label, "Text", function(original)
			local amount, real = Text.moneyIn(original), self.realIncome or self.from.income
			if not amount or not real or real <= 0 or not self.to.income then
				return original
			end
			return Text.money(original, amount / real * self.to.income)
		end))
	end

	-- Vlastní prompty při nošení (Place na volných podstavcích) mají jméno neseného.
	function Morph:dressCarryPrompts()
		local carrying = self.hold and not self.hold.endedAt and self.hold.player == LocalPlayer
		if not carrying then
			if #self.carryPins > 0 then
				releaseAll(self.carryPins)
				self.carryDone = {}
			end
			return
		end
		local home = World.homeOf(LocalPlayer)
		for _, slot in home and World.slots(home) or {} do
			for _, item in slot.podium:GetDescendants() do
				if item:IsA("ProximityPrompt") and not self.carryDone[item] and slot.podium ~= self.podium
					and Text.hasAny(item.ActionText, { "place", "swap", "put" }) then
					self.carryDone[item] = true
					self:dressPrompt(item, self.carryPins)
				end
			end
		end
	end

	function Tracker.at(plot, number)
		for _, morph in Tracker.morphs do
			if morph.plot == plot and morph.number == number then
				return morph
			end
		end
		return nil
	end

	function Tracker.stop(morph, reason)
		local place = table.find(Tracker.morphs, morph)
		if not place then
			return
		end
		table.remove(Tracker.morphs, place)
		for _, skin in morph.skins do
			pcall(skin.destroy, skin)
		end
		morph.skins = {}
		if morph.voiceLink then
			morph.voiceLink:Disconnect()
		end
		releaseAll(morph.podiumPins)
		releaseAll(morph.carryPins)
		releaseAll(morph.noticePins)
		Report.event("konec " .. morph.from.name .. " → " .. morph.to.name .. (reason and " (" .. reason .. ")" or ""))
		if Tracker.onStop then
			Tracker.onStop(morph, reason)
		end
	end

	-- Ze kterého podstavce si hráč brainrota vzal: kde zmizel nebo zprůhledněl a kdo k němu měl nejblíž.
	function Tracker.originOf(hold, now)
		local winner, top = nil, -math.huge
		for plot, numbers in Tracker.past do
			for number, entry in numbers do
				if (hold.key == nil or entry.key == hold.key) and hold.since - entry.at < 1.5 and entry.since < hold.since then
					local away = flat(hold.start, entry.slot.spot)
					local bonus = 0
					if entry.at < now then
						bonus = 40
					else
						local morph = Tracker.solidOf(entry.key)
						if morph and Skin.ghostOf(Shape.numbered(entry.model), morph.solid) > 0.2 then
							bonus = 40
						end
					end
					local touched = Tracker.touched
					if touched and hold.player == LocalPlayer and touched.podium == entry.slot.podium
						and math.abs(hold.since - touched.at) < 3 then
						bonus = 100
					end
					local score = bonus - away
					if (away < 30 and (hold.key or bonus > 0) or bonus == 100) and score > top then
						winner, top = { plot = plot, number = number }, score
					end
				end
			end
		end
		return winner
	end

	function Tracker.solidOf(id)
		for _, morph in Tracker.morphs do
			if morph.from.key == id then
				return morph
			end
		end
		return nil
	end

	-- Kde nesený brainrot přistál: nový kus stejného druhu u zloděje doma, jinde, nebo zpátky na svém místě.
	function Tracker.land(morph, rest, now)
		local hold = morph.hold
		local home = World.homeOf(hold.player)
		local winner = best(rest, function(item)
			local owner = Tracker.claimed[item.model]
			if item.species ~= morph.from or owner and owner ~= morph then
				return nil
			end
			if item.plot == morph.plot and item.slot.number == morph.number then
				local solid = Skin.ghostOf(Shape.numbered(item.model), morph.solid) < 0.2
				return solid and now - hold.endedAt > 0.4 and 0 or nil
			end
			if morph.before[item.model] then
				return nil
			end
			local delay = math.abs(Tracker.seen[item.model].at - hold.endedAt)
			if item.plot ~= home and delay > 4 then
				return nil
			end
			return 100 + (item.plot == home and 60 or 0) - math.min(delay, 20) * 3
				- math.min(flat(hold.last, item.slot.spot) / 10, 20)
		end)
		if not winner then
			return nil
		end
		local back = winner.plot == morph.plot and winner.slot.number == morph.number
		Report.event(back and "vrátil se na místo" or "stojí v " .. winner.plot.Name .. " na místě " .. winner.slot.number)
		morph.plot, morph.number, morph.hold, morph.hotAt = winner.plot, winner.slot.number, nil, now
		hold.morph, hold.origin = nil, { plot = morph.plot, number = morph.number }
		return winner
	end

	function Tracker.step(now)
		local wanted = {}
		for _, morph in Tracker.morphs do
			wanted[morph.from.key] = true
		end
		if next(wanted) == nil then
			table.clear(Tracker.holds)
			table.clear(Tracker.past)
			return
		end

		local carried = {}
		for _, player in Players:GetPlayers() do
			local model, species, root, stealing = World.heldBy(player)
			local id = species and species.key or nil
			local hold = Tracker.holds[player]
			if root and (model and (not id or wanted[id]) or not model and stealing) then
				if hold and not hold.endedAt and hold.key ~= id then
					hold.endedAt, hold.model = now, nil
				end
				if not hold or hold.endedAt and (now - hold.endedAt > 0.35 or hold.key ~= id) then
					hold = { player = player, since = now, start = root.Position, key = id }
					Tracker.holds[player] = hold
					Report.event(player.Name .. " nese " .. (species and species.name or "něco neznámého")
						.. " (" .. (model and model:GetFullName() or "model nevidím") .. ")")
				end
				hold.model, hold.last, hold.endedAt = model, root.Position, nil
				if model then
					carried[model] = id or true
					Tracker.seen[model] = nil
				end
			elseif hold and not hold.endedAt then
				hold.endedAt, hold.model = now, nil
			end
		end
		for player, hold in Tracker.holds do
			if not player.Parent and not hold.endedAt then
				hold.endedAt, hold.model = now, nil
			end
			if hold.endedAt and now - hold.endedAt > 300 then
				Tracker.holds[player] = nil
			end
		end

		local rest = {}
		for _, plot in World.plots() do
			for _, item in World.residents(plot, wanted) do
				if not carried[item.model] then
					table.insert(rest, item)
					local number, seen = item.slot.number, Tracker.seen[item.model]
					if not seen or seen.plot ~= plot or seen.number ~= number then
						Tracker.seen[item.model] = { plot = plot, number = number, at = now }
					end
					local past = Tracker.past[plot] or {}
					Tracker.past[plot] = past
					local entry = past[number]
					if not entry or entry.model ~= item.model then
						entry = { key = item.species.key, model = item.model, slot = item.slot, since = entry and entry.key == item.species.key and entry.since or now }
						past[number] = entry
					end
					entry.at, entry.slot = now, item.slot
				end
			end
		end

		for _, numbers in Tracker.past do
			for number, entry in numbers do
				if now - entry.at > 10 then
					numbers[number] = nil
				end
			end
		end

		for _, hold in Tracker.holds do
			if not hold.endedAt and now - hold.since < 1.5 then
				hold.origin = Tracker.originOf(hold, now) or hold.origin
			end
		end

		Tracker.claimed = {}
		for _, morph in Tracker.morphs do
			for real in morph.skins do
				Tracker.claimed[real] = morph
			end
		end
		for _, morph in Tracker.morphs do
			Tracker.trace(morph, rest, now)
		end

		local roots, others = {}, {}
		for _, item in rest do
			table.insert(others, item.model)
		end
		for model, id in carried do
			if wanted[id] then
				table.insert(others, model)
			end
		end
		for _, morph in Tracker.morphs do
			for real, skin in morph.skins do
				roots[real] = real
			end
			if morph.podium then
				roots[morph.podium] = morph.podium
			end
			local hold = morph.hold
			if hold and not hold.endedAt and hold.player.Character then
				roots[hold.player.Character] = hold.player.Character
			end
		end
		local list = Tags.around(roots)
		for _, morph in Tracker.morphs do
			for _, skin in morph.skins do
				skin:update(now, list, others)
			end
		end
	end

	function Tracker.trace(morph, rest, now)
		local hold = morph.hold
		if hold and not hold.endedAt and hold.origin
			and (hold.origin.plot ~= morph.plot or hold.origin.number ~= morph.number) then
			-- Další důkazy ukázaly, že ho vzal z jiného podstavce. Není náš.
			local skin = hold.model and morph.skins[hold.model]
			if skin then
				skin:destroy()
				morph.skins[hold.model], Tracker.claimed[hold.model] = nil, nil
			end
			hold.morph, morph.hold, hold = nil, nil, nil
		end
		if not hold or hold.endedAt then
			for _, candidate in Tracker.holds do
				if not candidate.endedAt and not candidate.morph then
					local origin = candidate.origin
					local taken = origin and origin.plot == morph.plot and origin.number == morph.number
					local again = not origin and hold and candidate.key == morph.from.key and flat(candidate.start, hold.last) < 25
					if taken or again then
						candidate.morph, morph.hold, hold = morph, candidate, candidate
						morph.hotAt, morph.before = now, {}
						for _, item in rest do
							morph.before[item.model] = true
						end
						Report.event(candidate.player.Name .. " vzal " .. morph.from.name .. " → " .. morph.to.name)
						break
					end
				end
			end
		end

		local home, placeOf = nil, {}
		for _, item in rest do
			placeOf[item.model] = item
			if item.species == morph.from and item.plot == morph.plot and item.slot.number == morph.number then
				home = item
			end
		end
		if not home and not (hold and not hold.endedAt) then
			-- Stejný kus na jiném místě je jistota, není co odhadovat.
			for real in morph.skins do
				local item = placeOf[real]
				if item then
					morph.plot, morph.number, morph.hold, morph.hotAt = item.plot, item.slot.number, nil, now
					home = item
					Report.event("přesunul se do " .. item.plot.Name .. " na místo " .. item.slot.number)
					break
				end
			end
		end
		if morph.hold and morph.hold.endedAt then
			home = Tracker.land(morph, rest, now) or home
		end
		hold = morph.hold

		local covered = {}
		if home then
			covered[home.model] = true
		end
		if hold and not hold.endedAt and hold.model then
			covered[hold.model] = true
		end
		for real, skin in morph.skins do
			local gone = not real:IsDescendantOf(Workspace)
			if not gone and not covered[real] and home and placeOf[real] and skin.ghost < 0.2 then
				-- Plný kus na místě, odkud náš prokazatelně odešel, je někdo jiný.
				skin.strayAt = skin.strayAt or now
				gone = now - skin.strayAt > 1.5
			else
				skin.strayAt = nil
			end
			if gone then
				skin:destroy()
				morph.skins[real] = nil
			end
		end
		for real in covered do
			local owner = Tracker.claimed[real]
			if not morph.skins[real] and (not owner or owner == morph) then
				local skin = Skin.new(morph, real, home == nil or real ~= home.model)
				if skin then
					morph.skins[real], Tracker.claimed[real] = skin, morph
				end
			end
		end
		morph:dressPodium(home and home.slot or nil)
		morph:dressCarryPrompts()

		Tracker.expire(morph, home, now)
	end

	-- Proměna končí, když je brainrot prokazatelně pryč: prodaný, vyměněný, nebo se ztratil z dohledu.
	function Tracker.expire(morph, home, now)
		local hold = morph.hold
		if home or hold and not hold.endedAt or next(morph.skins) then
			morph.missingAt = nil
			return
		end
		morph.missingAt = morph.missingAt or now
		if hold and now - morph.missingAt < 120 or now - (morph.checkedAt or 0) < 1 then
			return
		end
		morph.checkedAt = now
		local missing = now - morph.missingAt
		if hold then
			task.defer(Tracker.stop, morph, "zmizel mi z dohledu")
			return
		end
		local spot, taken = nil, false
		for _, slot in morph.plot.Parent and World.slots(morph.plot) or {} do
			spot = slot.number == morph.number and slot.spot or spot
		end
		for _, item in morph.plot.Parent and World.residents(morph.plot) or {} do
			taken = taken or item.slot.number == morph.number and item.species ~= morph.from
		end
		-- Zdálky hra modely schovává, takže prázdné místo je důkaz jen zblízka.
		local _, root = World.characterOf(LocalPlayer)
		local close = spot and root and flat(root.Position, spot) < 80
		if taken and missing > 2 or close and missing > 8 or not morph.plot.Parent then
			task.defer(Tracker.stop, morph, taken and "na jeho místě už stojí jiný" or "už v základně není")
		end
	end

	---------------------------------------------------------------- zvuky a oznámení

	local Voices = {}

	function Voices.of(species)
		for _, root in { ReplicatedStorage:FindFirstChild(GAME.sounds) or false, SoundService } do
			for _, name in { species.index, species.name } do
				local found = root and root:FindFirstChild(name, true)
				found = found and (found:IsA("Sound") and found or found:FindFirstChildWhichIsA("Sound", true))
				if found and found.SoundId ~= "" then
					return found
				end
			end
		end
		return nil
	end

	function Voices.play(sound)
		if not sound then
			return
		end
		local copy = Instance.new("Sound")
		copy.SoundId, copy.Volume, copy.PlaybackSpeed = sound.SoundId, sound.Volume, sound.PlaybackSpeed
		copy.Parent = SoundService
		copy:Play()
		task.delay(12, function()
			copy:Destroy()
		end)
	end

	function Voices.check(sound)
		if not sound:IsA("Sound") then
			return
		end
		task.defer(function()
			for _, morph in Tracker.morphs do
				if morph.voiceFrom and sound.SoundId == morph.voiceFrom.SoundId and sound ~= morph.voiceFrom then
					local frame = sound.Parent and Shape.frame(sound.Parent)
					local near = not frame
					for _, skin in morph.skins do
						near = near or (frame.Position - skin:pivot().Position).Magnitude < 14
					end
					if near and (frame or morph:isHot()) then
						morph:swapVoice(sound)
						return
					end
				end
			end
		end)
	end
	listen(SoundService.DescendantAdded, Voices.check)
	if not lite then
		listen(Workspace.DescendantAdded, Voices.check)
	end

	local Notices = { recent = {} }

	-- Je v mojí základně ještě jiný neproměněný kus stejného druhu? Pak se jméno mění, jen když se s tím naším něco děje.
	function Notices.sure(morph)
		if morph:isHot() then
			return true
		end
		local mine = World.mine
		for _, item in mine and World.residents(mine, { [morph.from.key] = true }) or {} do
			if not Tracker.at(mine, item.slot.number) then
				return false
			end
		end
		return true
	end

	function Notices.check(label)
		for _, morph in Tracker.morphs do
			local text = label.Text
			if Text.rename(text, morph.from, morph.to) ~= text and not morph.noticed[label] then
				if Notices.sure(morph) then
					morph.noticed[label] = true
					table.insert(morph.noticePins, Pin.new(label, "Text", function(original)
						return Notices.sure(morph) and Text.rename(original, morph.from, morph.to) or original
					end))
				else
					Notices.recent[label] = os.clock()
				end
			end
		end
	end

	function Notices.watch(gui)
		local function add(label)
			if label:IsA("TextLabel") then
				label:GetPropertyChangedSignal("Text"):Connect(function()
					if alive then
						Notices.check(label)
					end
				end)
				Notices.check(label)
			end
		end
		for _, item in gui:GetDescendants() do
			add(item)
		end
		listen(gui.DescendantAdded, add)
	end
	for _, name in GAME.noticeGuis do
		local gui = PlayerGui:FindFirstChild(name)
		if gui then
			Notices.watch(gui)
		end
	end
	listen(PlayerGui.ChildAdded, function(gui)
		if table.find(GAME.noticeGuis, gui.Name) then
			Notices.watch(gui)
		end
	end)

	function Notices.step(now)
		for _, morph in Tracker.morphs do
			for place = #morph.noticePins, 1, -1 do
				if not morph.noticePins[place].object:IsDescendantOf(game) then
					table.remove(morph.noticePins, place).link:Disconnect()
				end
			end
		end
		for label, at in Notices.recent do
			if now - at > 3 or not label.Parent then
				Notices.recent[label] = nil
			else
				for _, morph in Tracker.morphs do
					if morph:isHot() then
						Notices.recent[label] = nil
						Notices.check(label)
						break
					end
				end
			end
		end
	end

	listen(PromptService.PromptTriggered, function(prompt, player)
		if player == nil or player == LocalPlayer then
			for _, morph in Tracker.morphs do
				if morph.podium and prompt:IsDescendantOf(morph.podium) then
					morph.hotAt = os.clock()
				end
			end
			local podium = prompt.Parent
			while podium and podium.Parent and podium.Parent.Name ~= GAME.podiums do
				podium = podium.Parent
			end
			Tracker.touched = { podium = podium, at = os.clock() }
			Tracker.dirty = true
		end
	end)

	-- Okénko promptu si texty mohlo přečíst dřív, než je proměna stihla přepsat.
	listen(PromptService.PromptShown, function(prompt)
		Tracker.dirty = true
		task.wait(0.05)
		local box = PlayerGui:FindFirstChild(GAME.promptGui)
		for _, morph in Tracker.morphs do
			if box and (morph.podiumDone[prompt] or morph.carryDone[prompt]) then
				for _, gui in box:GetChildren() do
					if gui:IsA("BillboardGui") and gui.Adornee == prompt.Parent then
						for _, item in gui:GetDescendants() do
							if item:IsA("TextLabel") then
								item.Text = Text.rename(item.Text, morph.from, morph.to)
							end
						end
					end
				end
			end
		end
	end)

	---------------------------------------------------------------- hlídání světa a snímková smyčka

	local function wake(child)
		if #Tracker.morphs > 0 and child:IsA("Model") then
			Tracker.dirty = true
			task.delay(0.06, function()
				Tracker.dirty = true
			end)
		end
	end

	local function watchPlayer(player)
		local function watch(character)
			listen(character.ChildAdded, wake)
			listen(character.ChildRemoved, wake)
		end
		if player.Character then
			watch(player.Character)
		end
		listen(player.CharacterAdded, watch)
		listen(player:GetAttributeChangedSignal(GAME.stealingAttribute), function()
			Tracker.dirty = true
		end)
	end

	local watchedPlots = {}
	local function watchPlots()
		for _, plot in World.plots() do
			if not watchedPlots[plot] then
				watchedPlots[plot] = true
				listen(plot.ChildAdded, wake)
				listen(plot.ChildRemoved, wake)
			end
		end
	end

	local Loop = { frame = 0, name = "BrainrotPromena" }

	function Loop.run()
		local now = os.clock()
		local delta = math.clamp(now - (Loop.at or now), 0, 0.1)
		Loop.at = now
		Loop.frame += 1
		if Tracker.dirty or now >= Tracker.nextAt then
			Tracker.dirty, Tracker.nextAt = false, now + (lite and 0.25 or 0.2)
			Report.guard("hlídání", Tracker.step, now)
			Report.guard("oznámení", Notices.step, now)
		end
		for _, morph in Tracker.morphs do
			for real, skin in morph.skins do
				if real:IsDescendantOf(Workspace) then
					skin:follow(delta)
				else
					Tracker.dirty = true
				end
			end
		end
		Style.step(now, Loop.frame)
	end

	---------------------------------------------------------------- efekt a spuštění proměny

	local Effects = {}

	function Effects.tween(object, seconds, goal, style)
		local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		local made = TweenService:Create(object, info, goal)
		made:Play()
		return made
	end

	function Effects.glow(model, color, seconds, fill)
		local glow = Instance.new("Highlight")
		glow.Adornee, glow.FillColor, glow.OutlineColor = model, color, color
		glow.FillTransparency, glow.OutlineTransparency = fill, 0
		glow.Parent = visuals
		Effects.tween(glow, seconds, { FillTransparency = 1, OutlineTransparency = 1 }, Enum.EasingStyle.Quad)
		task.delay(seconds + 0.1, function()
			glow:Destroy()
		end)
	end

	function Effects.burst(position, colors)
		local part = Instance.new("Part")
		part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery = true, false, false, false
		part.Transparency, part.Size, part.Position = 1, Vector3.new(3, 3, 3), position
		local sparks = Instance.new("ParticleEmitter")
		sparks.Enabled = false
		sparks.Color = ColorSequence.new(colors[1], colors[2])
		sparks.Lifetime = NumberRange.new(0.5, 1.1)
		sparks.Speed = NumberRange.new(8, 16)
		sparks.SpreadAngle = Vector2.new(180, 180)
		sparks.Drag = 4
		sparks.LightEmission = 0.8
		sparks.Size = NumberSequence.new(0.7, 0)
		sparks.Parent = part
		part.Parent = visuals
		sparks:Emit(45)
		task.delay(1.6, function()
			part:Destroy()
		end)
	end

	function Tracker.start(item, to)
		local template = Assets.template(to)
		if not template then
			return false
		end
		if not usable(item.model) or not item.model:IsDescendantOf(Workspace) then
			return false, "Ten už v základně nestojí, vyber ho znovu."
		end
		local previous = Tracker.at(item.plot, item.slot.number)
		if previous then
			Tracker.stop(previous)
		end
		local from = item.species
		from.longer = Species.longer(from)
		local solid = {}
		for id, part in Shape.numbered(item.model) do
			solid[id] = part.Transparency
		end
		local pivot = item.model:GetPivot()
		local stand, pose = item.slot.pivot, World.standing(to)
		local morph = setmetatable({
			from = from,
			to = to,
			plot = item.plot,
			number = item.slot.number,
			template = template,
			sizes = Shape.sizes(item.model),
			solid = solid,
			offset = stand and pose and pivot:ToObjectSpace(stand * pose) or CFrame.new(),
			up = pivot:VectorToObjectSpace(Vector3.new(0, 1, 0)),
			pivots = {},
			skins = {},
			before = {},
			noticed = setmetatable({}, { __mode = "k" }),
			podiumPins = {},
			podiumDone = {},
			carryPins = {},
			carryDone = {},
			noticePins = {},
			voiceFrom = Voices.of(from),
			voiceTo = Voices.of(to),
			realIncome = item.income,
			hotAt = os.clock(),
		}, Morph)
		if morph.offset.Position.Magnitude > 6 then
			-- Skutečný kus nestojí u bodu Spawn, takže se drží přesně jeho místa.
			morph.offset = CFrame.new()
		end
		for _, plot in World.plots() do
			local podiums = plot:FindFirstChild(GAME.podiums)
			morph.like = morph.like or podiums and Tags.sample(to, Tags.around({ podiums }))
			breathe()
		end
		Effects.glow(item.model, WHITE, 0.25, 0)
		task.wait(0.12)
		if morph.voiceFrom then
			morph.voiceLink = morph.voiceFrom.Played:Connect(function()
				if morph.voiceFrom:IsDescendantOf(SoundService) and morph:isHot() then
					morph.voiceFrom:Stop()
					Voices.play(morph.voiceTo)
				end
			end)
		end
		table.insert(Tracker.morphs, morph)
		Tracker.dirty = true
		Report.event("proměna " .. from.name .. " → " .. to.name .. " v " .. item.plot.Name .. " na místě " .. item.slot.number)
		for _ = 1, 30 do
			if next(morph.skins) then
				break
			end
			task.wait()
		end
		local _, skin = next(morph.skins)
		if not skin then
			Tracker.stop(morph, "nepodařilo se ho převléct")
			return false, "Nepovedlo se ho převléct, pošli mi zprávu z 📋."
		end
		Effects.glow(skin.model, WHITE, 0.55, 0)
		Effects.burst(skin:pivot().Position + Vector3.new(0, 2.5, 0), { to.style.color, rgb(255, 92, 158) })
		Voices.play(morph.voiceTo)
		return true
	end

	---------------------------------------------------------------- brainroti v mojí základně

	local Base = { rows = {}, print = "" }

	function Base.read()
		local plot = World.findMine()
		if not plot then
			Base.rows = {}
			return
		end
		local residents = World.residents(plot)
		local podiums = plot:FindFirstChild(GAME.podiums)
		local tags = Tags.around({ podiums or plot })
		local rows = {}
		for _, item in residents do
			local position = item.model:GetPivot().Position
			local species = item.species
			local tag = best(tags, function(entry)
				if not Tags.belongs(entry, position) or species and not Tags.isTitleOf(entry.title, species) then
					return nil
				end
				return -flat(entry.position, position)
			end)
			if not species then
				-- Úplně nový brainrot: co o něm víme, je napsané přímo nad ním.
				local index = item.model:GetAttribute(GAME.indexAttribute)
				local near = tag and flat(tag.position, position) < 3 and tag.gui or nil
				species = Species.add(type(index) == "string" and index or item.model.Name, {
					DisplayName = near and Text.strip(Tags.textOf(near, "title")) or nil,
					Rarity = near and Text.strip(Tags.textOf(near, "rarity")) or nil,
					Generation = near and Tags.textOf(near, "income") or nil,
					Price = near and Tags.textOf(near, "price") or nil,
				})
				item.species = species
			end
			if species then
				item.mutation = Species.mutationOf(item.model)
				item.income = tag and Text.moneyIn(Text.strip(Tags.textOf(tag.gui, "income"))) or species.income
				table.insert(rows, item)
			end
		end
		table.sort(rows, function(a, b)
			if a.species.rank ~= b.species.rank then
				return a.species.rank < b.species.rank
			end
			if (a.income or 0) ~= (b.income or 0) then
				return (a.income or 0) > (b.income or 0)
			end
			return (tonumber(a.slot.number) or 0) < (tonumber(b.slot.number) or 0)
		end)
		Base.rows = rows
	end

	---------------------------------------------------------------- okno

	local Theme = {
		deep = rgb(13, 10, 25),
		top = rgb(38, 27, 72),
		panel = rgb(30, 22, 56),
		raised = rgb(48, 36, 86),
		line = rgb(92, 76, 148),
		muted = rgb(166, 154, 206),
		from = rgb(70, 218, 255),
		middle = rgb(156, 108, 255),
		to = rgb(255, 92, 158),
		money = rgb(255, 216, 96),
		good = rgb(122, 240, 128),
		warn = rgb(255, 196, 84),
		bad = rgb(255, 96, 110),
	}
	local BOLD, HEAVY, ROUND = Enum.Font.GothamBold, Enum.Font.GothamBlack, Enum.Font.FredokaOne
	local WIDTH, PAD, ROW, CARD = 188, 7, 22, 38
	local INNER = WIDTH - PAD * 2

	local Ui = { picked = nil, target = nil, open = 1, busy = false, filter = 0, visible = true, portraits = {} }

	local function make(class, properties, parent)
		local object = Instance.new(class)
		for name, value in properties do
			object[name] = value
		end
		object.Parent = parent
		return object
	end

	local function box(class, parent, x, y, width, height, properties)
		local object = make(class, properties or {}, nil)
		object.Position, object.Size = UDim2.fromOffset(x, y), UDim2.fromOffset(width, height)
		object.BorderSizePixel = 0
		if not (properties and properties.BackgroundColor3) then
			object.BackgroundTransparency = 1
		end
		object.Parent = parent
		return object
	end

	local function round(parent, radius)
		return make("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
	end

	local function outline(parent, color, thickness, transparency)
		return make("UIStroke", {
			Color = color,
			Thickness = thickness,
			Transparency = transparency or 0,
			ApplyStrokeMode = parent:IsA("TextLabel") and Enum.ApplyStrokeMode.Contextual or Enum.ApplyStrokeMode.Border,
		}, parent)
	end

	local function blend(colors)
		local points = {}
		for place, color in colors do
			table.insert(points, ColorSequenceKeypoint.new((place - 1) / (#colors - 1), color))
		end
		return ColorSequence.new(points)
	end

	local function shade(parent, colors, turn, transparency)
		return make("UIGradient", {
			Color = blend(colors),
			Rotation = turn or 0,
			Transparency = transparency or NumberSequence.new(0),
		}, parent)
	end

	local function write(parent, x, y, width, height, content, size, font, color, properties)
		local label = box("TextLabel", parent, x, y, width, height, properties)
		label.Text, label.TextSize, label.Font, label.TextColor3 = content, size, font, color or WHITE
		label.TextTruncate = Enum.TextTruncate.AtEnd
		return label
	end

	local LEFT = { TextXAlignment = Enum.TextXAlignment.Left }
	local RIGHT = { TextXAlignment = Enum.TextXAlignment.Right }

	local function press(button, action)
		local bounce = make("UIScale", {}, button)
		listen(button.Activated, function()
			bounce.Scale = 0.94
			Effects.tween(bounce, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
			Report.guard("tlačítko", action)
		end)
	end

	-- Šipka ze dvou čárek; znak ve fontu nemusí každé zařízení mít.
	local function arrow(parent, x, y, color)
		local holder = box("Frame", parent, x, y, 10, 10)
		for side = -1, 1, 2 do
			local bar = box("Frame", holder, 5 + side * 1.8, 5, 6, 2, {
				BackgroundColor3 = color,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Rotation = -45 * side,
			})
			round(bar, 1)
		end
		return holder
	end

	local screen = make("ScreenGui", {
		Name = "BrainrotPromena",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 998,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, nil)
	mountGui(screen)
	for _ = 1, 90 do
		if screen.AbsoluteSize.X > 50 then
			break
		end
		task.wait()
	end

	local touch = UserInputService.TouchEnabled
	local zoom = touch and math.clamp(screen.AbsoluteSize.Y / 390, 0.9, 1.35) or math.clamp(screen.AbsoluteSize.Y / 700, 1, 2)
	local window = box("Frame", screen, 0, 0, WIDTH, 200)
	local windowScale = make("UIScale", { Scale = zoom }, window)

	-- Měkká záře okolo okna.
	local halos = {}
	for place, spread in { 9, 5 } do
		local halo = box("Frame", window, -spread, -spread, WIDTH + spread * 2, 200 + spread * 2, {
			BackgroundColor3 = WHITE,
			BackgroundTransparency = place == 1 and 0.93 or 0.87,
		})
		round(halo, 16 + spread)
		shade(halo, { Theme.from, Theme.middle, Theme.to }, 60)
		halos[halo] = spread
	end
	local panel = box("Frame", window, 0, 0, WIDTH, 200, { BackgroundColor3 = WHITE, Active = true })
	round(panel, 16)
	shade(panel, { Theme.top, Theme.deep, Theme.deep }, 78)
	local edge = outline(panel, WHITE, 1.6)
	local edgeColors = shade(edge, { Theme.from, Theme.middle, Theme.to, Theme.middle, Theme.from })

	local header = box("Frame", panel, 0, 0, WIDTH, 28, { Active = true })
	local title = write(header, 11, 5, 66, 19, "Brainrot", 16, ROUND, WHITE, LEFT)
	shade(title, { Theme.from, Theme.middle, Theme.to })
	write(header, 78, 8, 50, 14, "PROMĚNA", 8, HEAVY, Theme.muted, LEFT)

	local function headerButton(place, sign, color, action)
		local button = box("TextButton", header, WIDTH - 5 - place * 19, 6, 17, 17, {
			BackgroundColor3 = color,
			BackgroundTransparency = 0.25,
			AutoButtonColor = false,
			Text = "",
		})
		round(button, 6)
		write(button, 0, 0, 17, 17, sign, 9, BOLD)
		press(button, action)
	end

	---- karta s vybraným brainrotem

	local function newCard(step, accent, emptyTitle, action)
		local card = box("TextButton", panel, PAD, 30, INNER, CARD, {
			BackgroundColor3 = WHITE,
			AutoButtonColor = false,
			Text = "",
		})
		round(card, 11)
		shade(card, { Theme.raised, Theme.panel }, 90)
		local border = outline(card, accent, 1.2, 0.55)
		local frame = box("Frame", card, 4, 4, 30, 30, { BackgroundColor3 = WHITE })
		round(frame, 8)
		local tint = shade(frame, { accent, Theme.deep }, 70)
		local mark = write(frame, 0, 0, 30, 30, tostring(step), 17, ROUND, WHITE)
		local viewport = box("ViewportFrame", frame, 0, 0, 30, 30, {
			Ambient = rgb(205, 200, 220),
			LightColor = WHITE,
			LightDirection = Vector3.new(-0.5, -1, -0.6),
		})
		round(viewport, 8)
		local self = {
			button = card,
			border = border,
			accent = accent,
			emptyTitle = emptyTitle,
			step = step,
			mark = mark,
			tint = tint,
			viewport = viewport,
			title = write(card, 40, 5, INNER - 59, 15, emptyTitle, 11, BOLD, WHITE, LEFT),
			detail = write(card, 40, 19, INNER - 59, 13, "", 9, BOLD, Theme.muted, LEFT),
			arrow = arrow(card, INNER - 18, 14, accent),
		}
		press(card, action)
		return self
	end

	-- Malý otáčivý náhled modelu v kartě.
	function Ui.portrait(card, species, source)
		card.viewport:ClearAllChildren()
		Ui.portraits[card] = nil
		card.mark.Visible = true
		card.mark.Text = species and string.sub(Text.key(species.name), 1, 1):upper() or tostring(card.step)
		card.tint.Color = blend({ species and species.style.color ~= WHITE and species.style.color or card.accent, Theme.deep })
		local model = source and Assets.prepare({ model = source, name = "Portrait" })
		if not model then
			return
		end
		local camera = Instance.new("Camera")
		camera.FieldOfView = 30
		model:PivotTo(CFrame.new())
		local middleFrame, size = model:GetBoundingBox()
		local room = Instance.new("WorldModel")
		room.Parent, camera.Parent = card.viewport, card.viewport
		model.Parent = room
		card.viewport.CurrentCamera = camera
		card.mark.Visible = false
		Ui.portraits[card] = {
			camera = camera,
			center = middleFrame.Position,
			distance = size.Magnitude / 2 / math.tan(math.rad(15)) * 0.86,
		}
		task.defer(function()
			if model:IsDescendantOf(game) then
				pcall(Assets.animate, model, species)
			end
		end)
	end

	function Ui.turnPortraits(now)
		local angle = math.rad(math.sin(now * 0.7) * 38 + 215)
		local side = Vector3.new(math.sin(angle), 0.24, math.cos(angle)).Unit
		for _, view in Ui.portraits do
			view.camera.CFrame = CFrame.lookAt(view.center + side * view.distance, view.center)
		end
	end

	---- posuvný seznam, kreslí jen řádky, které jsou vidět

	local function newList(parent, accent, action)
		local scroll = box("ScrollingFrame", parent, 3, 3, INNER - 6, 0, {
			ScrollBarThickness = 2,
			ScrollBarImageColor3 = accent,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ElasticBehavior = Enum.ElasticBehavior.Never,
			CanvasSize = UDim2.new(),
		})
		local empty = write(parent, 10, 6, INNER - 20, 36, "", 9, BOLD, Theme.muted, { TextWrapped = true })
		local self = { scroll = scroll, empty = empty, items = {}, pool = {} }

		function self.draw()
			local ratio = math.max(scroll.AbsoluteSize.X / scroll.Size.X.Offset, 0.01)
			local first = math.floor(scroll.CanvasPosition.Y / (ROW * ratio))
			for place, row in self.pool do
				local item = self.items[first + place]
				row.item, row.button.Visible = item, item ~= nil
				if item then
					row.button.Position = UDim2.fromOffset(1, (first + place - 1) * ROW + 1)
					row.button.BackgroundColor3 = item.color
					row.bar.BackgroundColor3 = item.color
					row.border.Transparency = item.isPicked() and 0 or 1
					local cut = item.wide and 74 or 100
					row.name.Text, row.detail.Text = item.name, item.detail
					row.name.Size = UDim2.fromOffset(cut, ROW - 2)
					row.detail.Position = UDim2.fromOffset(cut + 12, 0)
					row.detail.Size = UDim2.fromOffset(INNER - 12 - cut - 17, ROW - 2)
					row.name.TextColor3 = item.nameColor or WHITE
					row.detail.TextColor3 = item.detailColor or Theme.money
				end
			end
		end

		function self.fill(items, message, keepPlace)
			self.items = items
			scroll.CanvasSize = UDim2.fromOffset(0, #items * ROW)
			if not keepPlace then
				scroll.CanvasPosition = Vector2.zero
			end
			empty.Visible, empty.Text = #items == 0, message
			self.draw()
		end

		function self.rows(count)
			while #self.pool < count + 2 do
				local button = box("TextButton", scroll, 1, 1, INNER - 12, ROW - 2, {
					BackgroundColor3 = WHITE,
					AutoButtonColor = false,
					Text = "",
					Visible = false,
				})
				round(button, 7)
				shade(button, { WHITE, WHITE }, 0, NumberSequence.new(0.62, 0.93))
				local bar = box("Frame", button, 3, 4, 3, ROW - 10, { BackgroundColor3 = WHITE })
				round(bar, 2)
				local row = {
					button = button,
					bar = bar,
					border = outline(button, accent, 1.4, 1),
					name = write(button, 10, 0, 100, ROW - 2, "", 9, BOLD, WHITE, LEFT),
					detail = write(button, 112, 0, 45, ROW - 2, "", 9, BOLD, Theme.money, RIGHT),
				}
				listen(button.Activated, function()
					if row.item then
						Report.guard("výběr", action, row.item)
					end
				end)
				table.insert(self.pool, row)
			end
		end
		listen(scroll:GetPropertyChangedSignal("CanvasPosition"), self.draw)
		listen(scroll:GetPropertyChangedSignal("AbsoluteSize"), self.draw)
		return self
	end

	local function newDrawer()
		local drawer = box("Frame", panel, PAD, 70, INNER, 0, {
			BackgroundColor3 = Theme.deep,
			BackgroundTransparency = 0.35,
			ClipsDescendants = true,
		})
		round(drawer, 10)
		return drawer
	end

	local cardFrom, cardTo, baseList, gameList
	cardFrom = newCard(1, Theme.from, "Koho proměnit", function()
		Ui.show(Ui.open == 1 and 0 or 1)
	end)
	cardTo = newCard(2, Theme.to, "Na koho", function()
		Ui.show(Ui.open == 2 and 0 or 2)
	end)
	local baseDrawer, gameDrawer = newDrawer(), newDrawer()
	baseList = newList(baseDrawer, Theme.from, function(item)
		Ui.pick(item.resident)
	end)
	gameList = newList(gameDrawer, Theme.to, function(item)
		Ui.aim(item.species)
	end)

	local search = box("TextBox", gameDrawer, 4, 4, INNER - 58, 19, {
		BackgroundColor3 = Theme.panel,
		ClearTextOnFocus = false,
		Font = BOLD,
		PlaceholderColor3 = Theme.muted,
		PlaceholderText = "Hledat…",
		Text = "",
		TextColor3 = WHITE,
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	round(search, 7)
	outline(search, Theme.line, 1, 0.5)
	make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 5) }, search)
	local filter = box("TextButton", gameDrawer, INNER - 50, 4, 46, 19, {
		BackgroundColor3 = Theme.panel,
		AutoButtonColor = false,
		Text = "",
	})
	round(filter, 7)
	outline(filter, Theme.line, 1, 0.5)
	local filterLabel = write(filter, 1, 0, 44, 19, "Vše", 9, BOLD)
	gameList.scroll.Position = UDim2.fromOffset(3, 27)
	gameList.empty.Position = UDim2.fromOffset(10, 34)

	-- Kolečko se šipkou, které obě karty spojuje.
	local link = box("Frame", panel, WIDTH / 2 - 8, 0, 16, 16, { BackgroundColor3 = WHITE, ZIndex = 3 })
	round(link, 8)
	shade(link, { Theme.from, Theme.to }, 90)
	outline(link, Theme.deep, 2)
	arrow(link, 3, 3, WHITE)

	---- velké tlačítko

	local action = box("Frame", panel, PAD, 0, INNER, 34)
	local start = box("TextButton", action, 0, 0, INNER - 46, 34, { BackgroundColor3 = WHITE, AutoButtonColor = false, Text = "" })
	round(start, 12)
	local startColors = shade(start, { Theme.from, Theme.middle, Theme.to }, 12)
	local startEdge = outline(start, WHITE, 1.4, 0.7)
	local shine = box("Frame", start, 0, 0, INNER - 46, 34, { BackgroundColor3 = WHITE })
	round(shine, 12)
	local shineMove = shade(shine, { WHITE, WHITE }, 18, NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.42, 1),
		NumberSequenceKeypoint.new(0.5, 0.55),
		NumberSequenceKeypoint.new(0.58, 1),
		NumberSequenceKeypoint.new(1, 1),
	}))
	local startLabel = write(start, 0, 0, INNER - 46, 34, "START", 19, ROUND, WHITE)
	outline(startLabel, Theme.deep, 1.6, 0.25)
	local back = box("TextButton", action, INNER - 41, 0, 41, 34, { BackgroundColor3 = Theme.raised, AutoButtonColor = false, Text = "" })
	round(back, 12)
	outline(back, Theme.line, 1.2, 0.4)
	local backLabel = write(back, 0, 0, 41, 34, "ZPĚT", 10, HEAVY, Theme.muted)

	local statusDot = box("Frame", panel, PAD + 3, 0, 5, 5, { BackgroundColor3 = Theme.muted })
	round(statusDot, 3)
	local status = write(panel, PAD + 12, 0, INNER - 14, 22, "", 9, BOLD, Theme.muted, {
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
	})

	function Ui.say(kind, message)
		status.Text = message
		status.TextColor3 = kind == "info" and Theme.muted or WHITE
		statusDot.BackgroundColor3 = Theme[kind] or kind == "work" and Theme.middle or Theme.muted
	end

	---- rozložení: otevřený je vždy nejvýš jeden seznam

	function Ui.place(x, y)
		local size = screen.AbsoluteSize
		local scale = windowScale.Scale
		window.Position = UDim2.fromOffset(
			math.clamp(x, 8, math.max(size.X - WIDTH * scale - 8, 8)),
			math.clamp(y, 8, math.max(size.Y - Ui.height * scale - 8, 8))
		)
	end

	function Ui.arrange(seconds)
		local baseRows = math.clamp(#baseList.items, 2, 4)
		local first = Ui.open == 1 and baseRows * ROW + 6 or 0
		local second = Ui.open == 2 and 4 * ROW + 31 or 0
		local function move(object, goal)
			if seconds > 0 then
				Effects.tween(object, seconds, goal)
			else
				for name, value in goal do
					object[name] = value
				end
			end
		end
		local y = 30 + CARD
		move(cardFrom.border, { Transparency = Ui.open == 1 and 0 or 0.55 })
		move(cardTo.border, { Transparency = Ui.open == 2 and 0 or 0.55 })
		move(cardFrom.arrow, { Rotation = Ui.open == 1 and 180 or 0 })
		move(cardTo.arrow, { Rotation = Ui.open == 2 and 180 or 0 })
		move(baseDrawer, { Position = UDim2.fromOffset(PAD, y + 3), Size = UDim2.fromOffset(INNER, first) })
		baseList.scroll.Size = UDim2.fromOffset(INNER - 6, math.max(first - 6, 0))
		y += first > 0 and first + 3 or 0
		move(link, { Position = UDim2.fromOffset(WIDTH / 2 - 8, y - 4) })
		y += 8
		move(cardTo.button, { Position = UDim2.fromOffset(PAD, y) })
		y += CARD
		move(gameDrawer, { Position = UDim2.fromOffset(PAD, y + 3), Size = UDim2.fromOffset(INNER, second) })
		gameList.scroll.Size = UDim2.fromOffset(INNER - 6, math.max(second - 31, 0))
		y += second > 0 and second + 3 or 0
		move(action, { Position = UDim2.fromOffset(PAD, y + 7) })
		y += 41
		move(statusDot, { Position = UDim2.fromOffset(PAD + 3, y + 12) })
		move(status, { Position = UDim2.fromOffset(PAD + 12, y + 3) })
		Ui.height = y + 29
		move(panel, { Size = UDim2.fromOffset(WIDTH, Ui.height) })
		for halo, spread in halos do
			move(halo, { Size = UDim2.fromOffset(WIDTH + spread * 2, Ui.height + spread * 2) })
		end
		window.Size = UDim2.fromOffset(WIDTH, Ui.height)
	end

	function Ui.show(which)
		Ui.open = which
		Ui.arrange(0.28)
		Ui.place(window.Position.X.Offset, window.Position.Y.Offset)
	end

	---- výběr

	function Ui.morphOfPicked()
		local picked = Ui.picked
		return picked and Tracker.at(picked.plot, picked.slot.number) or nil
	end

	-- Delší jméno dostane menší písmo, ať se vejde celé.
	function Ui.fitting(name)
		return #name > 21 and 9 or #name > 16 and 10 or 11
	end

	function Ui.refresh()
		local picked, target = Ui.picked, Ui.target
		local morph = Ui.morphOfPicked()
		cardFrom.title.Text = picked and (picked.mutation and picked.mutation .. " " or "") .. picked.species.name or cardFrom.emptyTitle
		cardFrom.detail.Text = not picked and (#Base.rows > 0 and "v základně jich stojí " .. #Base.rows or "tvoje základna")
			or morph and "teď " .. morph.to.name
			or "$" .. Text.short(picked.income) .. "/s, místo " .. picked.slot.number
		cardFrom.title.TextSize = Ui.fitting(cardFrom.title.Text)
		cardFrom.detail.TextColor3 = not picked and Theme.muted or morph and Theme.to or Theme.money
		cardTo.title.Text = target and target.name or cardTo.emptyTitle
		cardTo.title.TextSize = Ui.fitting(cardTo.title.Text)
		cardTo.detail.Text = target and (target.rarity or "Nový") .. ", $" .. Text.short(target.income) .. "/s"
			or #Species.list > 0 and "vyber z " .. #Species.list .. " ze hry" or "kdokoliv ze hry"
		cardTo.detail.TextColor3 = target and target.style.color or Theme.muted
		local ready = picked ~= nil and target ~= nil and not Ui.busy
		startColors.Color = ready and blend({ Theme.from, Theme.middle, Theme.to }) or blend({ Theme.raised, Theme.raised })
		startLabel.TextTransparency = ready and 0 or 0.45
		startEdge.Transparency = ready and 0.35 or 0.8
		shine.Visible = ready
		backLabel.TextColor3 = #Tracker.morphs > 0 and WHITE or Theme.line
		baseList.draw()
		gameList.draw()
	end

	function Ui.fillBase()
		local items = {}
		local count = {}
		for _, resident in Base.rows do
			count[resident.species] = (count[resident.species] or 0) + 1
		end
		for _, resident in Base.rows do
			local morph = Tracker.at(resident.plot, resident.slot.number)
			local species = resident.species
			table.insert(items, {
				resident = resident,
				name = (resident.mutation and resident.mutation .. " " or "") .. species.name,
				detail = morph and "je " .. morph.to.name
					or (count[species] > 1 and "#" .. resident.slot.number .. "  " or "") .. "$" .. Text.short(resident.income) .. "/s",
				detailColor = morph and Theme.to or nil,
				wide = morph ~= nil or count[species] > 1,
				color = species.style.color,
				isPicked = function()
					return Ui.picked ~= nil and Ui.picked.slot.number == resident.slot.number and Ui.picked.plot == resident.plot
				end,
			})
		end
		local before = #baseList.items
		baseList.fill(items, World.mine and "V základně teď nikdo nestojí." or "Základnu nevidím. Postav se do ní.", true)
		if Ui.open == 1 and before ~= #items then
			Ui.arrange(0.28)
		end
	end

	function Ui.fillGame()
		local wanted = Text.key(search.Text)
		local rarity = RARITIES[Ui.filter]
		local items = {}
		for _, species in Species.list do
			if (not rarity or species.style == rarity) and string.find(species.nameKey .. " " .. species.key, wanted, 1, true) then
				table.insert(items, {
					species = species,
					name = species.name,
					detail = species.income and "$" .. Text.short(species.income) .. "/s" or "nový",
					color = species.style.color,
					isPicked = function()
						return Ui.target == species
					end,
				})
			end
		end
		gameList.fill(items, "Nikdo takový tu není.")
	end

	local function deselectMissing()
		local picked = Ui.picked
		if not picked or Tracker.at(picked.plot, picked.slot.number) then
			return
		end
		for _, resident in Base.rows do
			if resident.slot.number == picked.slot.number and resident.species == picked.species then
				Ui.picked = resident
				return
			end
		end
		Ui.picked = nil
		Ui.portrait(cardFrom)
	end

	function Ui.reload()
		Base.read()
		deselectMissing()
		local print = {}
		for _, resident in Base.rows do
			local morph = Tracker.at(resident.plot, resident.slot.number)
			table.insert(print, table.concat({
				resident.species.index, resident.slot.number, tostring(resident.income), tostring(resident.mutation), morph and morph.to.index or "",
			}, "|"))
		end
		local text = table.concat(print, "\n") .. tostring(World.mine)
		if text ~= Base.print then
			Base.print = text
			Ui.fillBase()
			Ui.refresh()
		end
	end

	function Ui.pick(resident)
		Ui.picked = resident
		local morph = Ui.morphOfPicked()
		local _, skin = next(morph and morph.skins or {})
		if resident.model.Parent then
			Effects.glow(skin and skin.model or resident.model, Theme.from, 2.2, 0.35)
			Ui.portrait(cardFrom, resident.species, resident.model)
		end
		task.spawn(Assets.acquire, resident.species, 3, true)
		Ui.show(Ui.target and 0 or 2)
		Ui.refresh()
		Ui.say("info", Ui.target and "Můžeš dát START." or "Teď vyber, na koho ho změnit.")
	end

	function Ui.aim(species)
		Ui.target = species
		Ui.portrait(cardTo, species)
		Ui.show(Ui.picked and 0 or 1)
		Ui.refresh()
		Ui.say("info", Ui.picked and "Můžeš dát START." or "Teď vyber, koho ze základny proměnit.")
		task.spawn(function()
			if Assets.acquire(species, 10, true) and Ui.target == species then
				Ui.portrait(cardTo, species, species.model)
			end
		end)
	end

	function Ui.run(work)
		if Ui.busy then
			return
		end
		Ui.busy = true
		Ui.refresh()
		task.spawn(function()
			local ok, problem = xpcall(work, function(message)
				return tostring(message) .. "\n" .. debug.traceback()
			end)
			Ui.busy = false
			if not ok then
				Report.facts["Chyba"] = problem
				warn("[Brainrot Proměna] " .. problem)
				Ui.say("bad", "Něco se nepovedlo, pošli mi zprávu z 📋.")
			end
			if alive then
				Ui.reload()
				Ui.refresh()
			end
		end)
	end

	-- Počká, až bude po ruce model cíle. Když ho hra sama nedá, vezme se z otevřeného Indexu.
	local function waitForModel(species)
		if Assets.acquire(species, 10) then
			return true
		end
		local asked = species
		for _ = 1, 90 do
			if not alive or Ui.target ~= asked then
				return false
			end
			Ui.say("warn", species.shadow and "V Indexu je zatím jen jako stín, z toho model nevezmu."
				or "Otevři ve hře Index a nech ho být, model si vezmu sám.")
			task.wait(1)
			if Assets.openShelf() then
				Ui.say("work", "Hledám v Indexu: " .. species.name .. "…")
				if Assets.acquire(species, 1) then
					return true
				end
			end
		end
		Ui.say("bad", "Model " .. species.name .. " jsem nenašel. Zkus START znovu.")
		return false
	end

	press(start, function()
		local resident, species = Ui.picked, Ui.target
		if Ui.busy then
			return
		elseif not resident then
			Ui.show(1)
			Ui.say("warn", "Nejdřív vyber, koho ze základny proměnit.")
			return
		elseif not species then
			Ui.show(2)
			Ui.say("warn", "Ještě vyber, na koho ho změnit.")
			return
		end
		Ui.show(0)
		Ui.run(function()
			Ui.say("work", "Beru model ze hry: " .. species.name .. "…")
			if not waitForModel(species) then
				return
			end
			if os.clock() - World.surveyedAt > 40 then
				World.survey()
			end
			Ui.say("work", "Proměňuju…")
			local done, problem = Tracker.start(resident, species)
			if done then
				Ui.say("good", resident.species.name .. " je teď " .. species.name .. ".")
				Ui.portrait(cardTo, species, species.model)
				remember()
			else
				Ui.say("bad", problem or "Model " .. species.name .. " se nedá zkopírovat.")
			end
		end)
	end)

	press(back, function()
		if Ui.busy or #Tracker.morphs == 0 then
			return
		end
		local picked = Ui.morphOfPicked()
		if picked then
			Tracker.stop(picked)
			Ui.say("info", picked.from.name .. " je zase sám sebou.")
		else
			local count = #Tracker.morphs
			while #Tracker.morphs > 0 do
				Tracker.stop(Tracker.morphs[1])
			end
			Ui.say("info", "Vráceno do původního stavu: " .. count)
		end
		Ui.reload()
		Ui.refresh()
	end)

	Tracker.onStop = function(morph, reason)
		if reason and alive then
			Ui.say("info", morph.to.name .. ": " .. reason .. ", proměna skončila.")
		end
		if alive then
			Ui.refresh()
		end
	end

	listen(search:GetPropertyChangedSignal("Text"), Ui.fillGame)
	press(filter, function()
		Ui.filter = (Ui.filter + 1) % (#RARITIES + 1)
		local rarity = RARITIES[Ui.filter]
		filterLabel.Text = rarity and string.gsub(rarity.name, "Brainrot ", "") or "Vše"
		filterLabel.TextColor3 = rarity and rarity.color or WHITE
		Ui.fillGame()
	end)

	---- schování do bubliny a posouvání

	local bubble = box("Frame", screen, 0, 0, 38, 38, { BackgroundColor3 = WHITE, Active = true, Visible = false })
	round(bubble, 19)
	shade(bubble, { Theme.from, Theme.middle, Theme.to }, 45)
	outline(bubble, WHITE, 1.8, 0.3)
	write(bubble, 0, 0, 38, 38, "✨", 18, BOLD)
	make("UIScale", { Scale = zoom }, bubble)

	local function drag(handle, object, dropped)
		local held, from, base, moved = nil, nil, nil, false
		listen(handle.InputBegan, function(input)
			if not held and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1) then
				held, from, moved = input, input.Position, false
				base = Vector2.new(object.Position.X.Offset, object.Position.Y.Offset)
			end
		end)
		listen(UserInputService.InputChanged, function(input)
			local mouse = held and held.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseMovement
			if held and (input == held or mouse) then
				local change = input.Position - from
				moved = moved or change.Magnitude > 6
				if moved then
					if object == window then
						Ui.place(base.X + change.X, base.Y + change.Y)
					else
						object.Position = UDim2.fromOffset(base.X + change.X, base.Y + change.Y)
					end
				end
			end
		end)
		listen(UserInputService.InputEnded, function(input)
			if input == held then
				held = nil
				dropped(moved)
			end
		end)
	end

	function Ui.minimize(small)
		Ui.visible = not small
		if small then
			bubble.Position = window.Position
		else
			Ui.place(bubble.Position.X.Offset, bubble.Position.Y.Offset)
			windowScale.Scale = zoom * 0.85
			Effects.tween(windowScale, 0.3, { Scale = zoom }, Enum.EasingStyle.Back)
		end
		window.Visible, bubble.Visible = not small, small
	end

	drag(header, window, function()
		Memory.window = { x = window.Position.X.Offset, y = window.Position.Y.Offset }
		remember()
	end)
	drag(bubble, bubble, function(moved)
		if not moved then
			Ui.minimize(false)
		end
	end)

	function Ui.step(now)
		if not Ui.visible then
			return
		end
		edgeColors.Rotation = now * 40 % 360
		shineMove.Offset = Vector2.new((now * 0.55 % 2) * 1.6 - 1.6, 0)
		Ui.turnPortraits(now)
	end

	---------------------------------------------------------------- zpráva pro ladění

	function Report.text()
		local lines = {
			VERSION,
			"Exekutor: " .. executor .. (lite and " (úsporný režim)" or ""),
			"Place " .. tostring(game.PlaceId) .. " verze " .. tostring(game.PlaceVersion),
			"Základna: " .. (World.mine and World.mine:GetFullName() or "-") .. " (" .. tostring(World.reason) .. "), míst "
				.. (World.mine and #World.slots(World.mine) or 0) .. ", brainrotů " .. #Base.rows,
			"Seznam: " .. #Species.list .. " (" .. Species.source .. ")",
		}
		for name, value in Report.facts do
			table.insert(lines, name .. ": " .. tostring(value))
		end
		local function tree(caption, root, depth, limit)
			table.insert(lines, "== " .. caption .. ": " .. (root and root:GetFullName() or "nenalezeno"))
			local count = 0
			local function walk(place, level)
				for _, child in place:GetChildren() do
					count += 1
					if count > limit then
						return
					end
					table.insert(lines, string.rep(" ", level) .. child.Name .. " [" .. child.ClassName .. "]"
						.. (child:IsA("TextLabel") and " " .. child.Text or "")
						.. (child:IsA("ProximityPrompt") and " " .. child.ObjectText .. " | " .. child.ActionText or ""))
					if level < depth then
						walk(child, level + 1)
					end
				end
			end
			if root then
				walk(root, 1)
			end
		end
		for _, morph in Tracker.morphs do
			local hold = morph.hold
			table.insert(lines, string.format("Proměna %s → %s, základna %s, místo %s, nese ho %s", morph.from.name, morph.to.name,
				morph.plot.Name, morph.number, hold and hold.player.Name or "nikdo"))
			for real, skin in morph.skins do
				table.insert(lines, string.format("  převlek %s, díly %d, duch %.2f, nápis %s, výška %.1f", real:GetFullName(), #skin.faded,
					skin.ghost, next(skin.tags) and next(skin.tags):GetFullName() or "žádný", skin.lift))
				for gui in skin.tags do
					tree("Nápis", gui, 3, 40)
				end
			end
			tree("Podstavec", morph.podium, 4, 70)
		end
		for _, player in Players:GetPlayers() do
			local model = World.heldBy(player)
			local stealing = player:GetAttribute(GAME.stealingAttribute)
			if model or stealing then
				table.insert(lines, player.Name .. ": " .. GAME.stealingAttribute .. "=" .. tostring(stealing) .. ", nese "
					.. (model and model:GetFullName() or "nevidím co"))
			end
		end
		table.insert(lines, "== Průběh")
		for _, event in Report.events do
			table.insert(lines, event)
		end
		return table.concat(lines, "\n")
	end

	local function close()
		if not alive then
			return
		end
		alive = false
		pcall(function()
			RunService:UnbindFromRenderStep(Loop.name)
		end)
		while #Tracker.morphs > 0 do
			Tracker.stop(Tracker.morphs[1])
		end
		for _, undo in cleanups do
			pcall(undo)
		end
		remember()
		screen:Destroy()
		visuals:Destroy()
		shared.BrainrotPromenaCleanup = nil
	end
	shared.BrainrotPromenaCleanup = close

	headerButton(1, "✕", rgb(222, 58, 84), close)
	headerButton(2, "–", Theme.raised, function()
		Ui.minimize(true)
	end)
	headerButton(3, "📋", Theme.raised, function()
		local ok, text = pcall(Report.text)
		text = ok and text or "Zpráva se nepovedla: " .. tostring(text)
		pcall(function()
			writefile("BrainrotPromena_zprava.txt", text)
		end)
		local copied = type(setclipboard) == "function" and pcall(setclipboard, text)
		Ui.say(copied and "good" or "info", copied and "Zpráva je zkopírovaná, vlož ji do chatu."
			or "Zpráva je v souboru BrainrotPromena_zprava.txt.")
	end)

	---------------------------------------------------------------- start

	baseList.rows(4)
	gameList.rows(4)
	Ui.arrange(0)
	Ui.place(tonumber(Memory.window.x) or screen.AbsoluteSize.X - WIDTH * zoom - (touch and 110 or 24), tonumber(Memory.window.y) or 56)
	Ui.refresh()
	Ui.say("work", "Hledám tvoji základnu…")
	Effects.tween(windowScale, 0.45, { Scale = zoom }, Enum.EasingStyle.Back)

	RunService:BindToRenderStep(Loop.name, Enum.RenderPriority.Last.Value, function()
		Report.guard("smyčka", Loop.run)
		Report.guard("okno", Ui.step, os.clock())
	end)

	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	listen(Players.PlayerAdded, watchPlayer)

	task.spawn(function()
		local function stage(name, work)
			Report.boot(name)
			Report.guard(name, work)
			task.wait(lite and 0.6 or 0)
		end
		stage("seznam", Species.load)
		stage("okno se seznamem", Ui.fillGame)
		stage("základna", function()
			watchPlots()
			Ui.reload()
		end)
		stage("moduly hry", function()
			Assets.module = gameModule(GAME.assets)
			Style.load()
		end)
		Report.boot("načteno, v klidu")
		Ui.refresh()
		if #Base.rows > 0 then
			Ui.say("good", "Našel jsem jich " .. #Base.rows .. ". Vyber, koho proměnit.")
		elseif World.mine then
			Ui.say("warn", "V základně teď nikdo nestojí.")
		else
			Ui.say("warn", "Základnu nevidím. Postav se do ní, najdu ji sám.")
		end
		stage("měření", World.survey)
		while alive do
			task.wait(1)
			if alive and not Ui.busy then
				local found = World.mine ~= nil
				watchPlots()
				Report.guard("základna", Ui.reload)
				if not found and World.mine then
					Ui.say("good", "Základnu mám, brainrotů v ní: " .. #Base.rows .. ".")
				end
			end
		end
	end)
end

local ok, problem = xpcall(main, function(message)
	return tostring(message) .. "\n" .. debug.traceback()
end)
if not ok then
	warn("[Brainrot Proměna] " .. problem)
	local screen = Instance.new("ScreenGui")
	screen.Name, screen.DisplayOrder, screen.ResetOnSpawn = "BrainrotPromenaChyba", 1000, false
	local label = Instance.new("TextLabel")
	label.AnchorPoint, label.Position, label.Size = Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 10), UDim2.fromOffset(420, 130)
	label.BackgroundColor3, label.TextColor3 = Color3.fromRGB(24, 16, 44), Color3.new(1, 1, 1)
	label.Font, label.TextSize, label.TextWrapped = Enum.Font.GothamBold, 11, true
	label.Text = "Chyba, vyfoť ji a pošli: " .. string.sub(problem, 1, 420)
	label.Parent = screen
	mountGui(screen)
	task.delay(25, function()
		screen:Destroy()
	end)
end
