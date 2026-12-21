extends Node3D
const TYP = ["Koral","Meta","Citron","Ocean","Broskev","Limetka"]
const JMENA = ["Korál","Máta","Citron","Oceán","Broskev","Limetka"]
const CENA = [0,650,750,850,950,1100]
var data = {"mince":1250,"garaz":[0],"vyber":0,"rychle":false,"vibrace":true,"den":"","rekord":0,"pomoc":true}
var ui = CanvasLayer.new()
var kamera = Camera3D.new()
var hrac = Node3D.new()
var svet = Node3D.new()
var stav = ""
var pruh = 0
var start_x = 0.0
var metry = 0.0
var energie = 100.0
var zisk = 0
var baterie = 0
var dalsi = 0.0
var info
var nabidka = 0
var stroj
var duvod = ""
var pismo = FontVariation.new()

func uloz():
	var f = FileAccess.open("user://profil.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(data))

func model(jmeno,p,rodic):
	var o = load("res://models/"+jmeno+".glb").instantiate()
	rodic.add_child(o)
	o.position = p
	return o

func _ready():
	if FileAccess.file_exists("user://profil.json"):
		data.merge(JSON.parse_string(FileAccess.get_file_as_string("user://profil.json")),true)
		data.vyber = int(data.vyber)
		data.garaz = data.garaz.map(func(x):return int(x))
	pismo.base_font = ThemeDB.fallback_font
	pismo.variation_embolden = 0.65
	for o in [svet,hrac,kamera,ui]: add_child(o)
	var e = Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("73cdfd")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.WHITE
	e.ambient_light_energy = 0.72
	e.fog_enabled = true
	e.fog_light_color = Color("bdeaff")
	e.fog_density = 0.009
	kamera.environment = e
	var slunce = DirectionalLight3D.new()
	add_child(slunce)
	slunce.rotation_degrees = Vector3(-48,-34,0)
	slunce.shadow_enabled = true
	slunce.light_energy = 1.25
	model("Jezdec",Vector3.ZERO,hrac)
	for i in range(12):
		var blok = model("Silnice",Vector3(0,0,12-12*i),svet)
		model("Palma",Vector3(-5.6,0,-2),blok)
		model("Palma",Vector3(5.5,0,4),blok)
		for j in [-3,3]:
			var dum = model(["Hotel","Kavarna","Byty","Dum"][(i+int(j>0))%4],Vector3(9.5,0,j),blok)
			dum.rotation.y = -PI/2
			dum.scale.y = 1.0+0.21*(i%3)
	var more = MeshInstance3D.new()
	more.mesh = BoxMesh.new()
	more.scale = Vector3(300,0.2,400)
	more.position = Vector3(-154,-0.45,0)
	more.material_override = StandardMaterial3D.new()
	more.material_override.albedo_color = Color("13bdd4")
	add_child(more)
	menu()

func karta(x,y,w,h,barva,stisk=null,vel=21,napis=""):
	var b = Button.new()
	b.position = Vector2(x,y)
	b.custom_minimum_size = Vector2(w,h)
	b.size = Vector2(w,h)
	b.text = napis
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font",pismo)
	b.add_theme_font_size_override("font_size",vel)
	for s in ["normal","hover","pressed"]:
		var panel = StyleBoxFlat.new()
		panel.bg_color = Color(barva).darkened(0.1 if s=="pressed" else 0.0)
		panel.set_corner_radius_all(21)
		panel.border_width_bottom = 5
		panel.border_color = Color(barva).darkened(0.23)
		b.add_theme_stylebox_override(s,panel)
		b.add_theme_color_override("font_"+("color" if s=="normal" else s+"_color"),Color("211949"))
	if stisk != null: b.pressed.connect(stisk)
	else: b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(b)
	return b

func tl(t,y,fn,zl=false):
	return karta(43,y,328,57,"ffda32" if zl else "fff2df",fn,21,t)

func okno(s):
	stav = s
	for b in ui.get_children():
		ui.remove_child(b)
		b.queue_free()

func ukaz(i):
	if is_instance_valid(stroj):
		stroj.hide()
		stroj.queue_free()
	stroj = model(TYP[i],Vector3.ZERO,hrac)

func menu():
	okno("menu")
	ukaz(data.vyber)
	hrac.position = Vector3.ZERO
	hrac.rotation = Vector3(0,2.38,0)
	hrac.get_child(0).show()
	kamera.position = Vector3(0,1.42,3.54)
	kamera.look_at(Vector3(0,1.01,0))
	karta(18,37,158,49,"fff2df",nastaveni,17,"Nastavení")
	karta(212,37,184,49,"ffdf58",odmena,17,"%d mincí  +"%data.mince)
	karta(65,118,284,82,"ffda32",null,45,"POP RIDE")
	tl("HRÁT",641,hrat,true)
	karta(43,713,158,57,"fff2df",obchod.bind(false),20,"Garáž")
	karta(213,713,158,57,"fff2df",obchod.bind(true),20,"Obchod")
	tl("Úkoly a rekord",786,ukoly)

func nastaveni():
	okno("volby")
	tl("Nastavení",196,null,true)
	tl("Tempo · "+("rychlé" if data.rychle else "klidné"),277,prepni.bind("rychle"))
	tl("Vibrace · "+("ano" if data.vibrace else "ne"),347,prepni.bind("vibrace"))
	tl("Nápověda · "+("ano" if data.pomoc else "ne"),417,prepni.bind("pomoc"))
	tl("Hotovo",522,menu,true)

func prepni(k):
	data[k] = !data[k]
	uloz()
	nastaveni()

func odmena():
	okno("bonus")
	var dnes = Time.get_date_string_from_system()
	tl("Denní odměna",240,null)
	if dnes != data.den:
		tl("Vyzvednout 50 mincí",325,vyzvedni.bind(dnes),true)
	else: tl("Dnes už máš vybráno",325,null)
	tl("Zpět",405,menu)

func vyzvedni(den):
	data.den = den
	data.mince += 50
	uloz()
	menu()

func ukoly():
	okno("ukoly")
	tl("Rekord   %d m"%data.rekord,176,null,true)
	tl("Poslední jízda",259,null)
	tl("Vzdálenost   %d / 500 m"%metry,331,null)
	tl("Mince   %d / 20"%zisk,403,null)
	tl("Dobití   %d / 1"%baterie,475,null)
	tl("Zpět",569,menu,true)

func obchod(prodej):
	okno("obchod")
	hrac.get_child(0).hide()
	kamera.position = Vector3(0,1.1,2.47)
	kamera.look_at(Vector3(0,0.28,0))
	tl(("Obchod" if prodej else "Garáž")+"  ·  %d mincí"%data.mince,65,null)
	for i in range(6):
		if not prodej and not i in data.garaz: continue
		var text = JMENA[i]+"  "+("✓" if i==data.vyber else ("Vybrat" if i in data.garaz else str(CENA[i])))
		karta(22+188*(i%2),516+72*floori(i/2.0),181,58,"ffda32" if i==data.vyber else "fff2df",volba.bind(i),16,text)
	tl("Zpět",770,menu)

func volba(i):
	nabidka = i
	ukaz(i)
	if i in data.garaz:
		data.vyber = i
		uloz()
		obchod(false)
		return
	okno("nakup")
	tl("Koupit · "+JMENA[i]+"?",94,null)
	if data.mince >= CENA[i]: tl("Koupit za %d mincí"%CENA[i],585,koupit,true)
	else: tl("Chybí %d mincí"%(CENA[i]-data.mince),585,null)
	tl("Zrušit",658,zrus)

func zrus():
	ukaz(data.vyber)
	obchod(true)

func koupit():
	data.mince -= CENA[nabidka]
	data.garaz.append(nabidka)
	volba(nabidka)

func hrat():
	if data.pomoc:
		okno("navod")
		tl("Tahem změň pruh",165,null)
		tl("Sbírej mince a baterie",235,null)
		tl("Rozumím",676,start,true)
	else: start()

func start():
	for o in get_tree().get_nodes_in_group("predmet"): o.free()
	pruh = 0
	hrac.position = Vector3.ZERO
	hrac.rotation = Vector3.ZERO
	metry = 0
	dalsi = 20
	energie = 100
	zisk = 0
	baterie = 0
	jizda()

func jizda():
	okno("hra")
	karta(14,40,90,52,"fff2df",pauza,17,"Pauza")
	info = karta(113,40,287,52,"ffda32",null,17,"")

func pauza():
	okno("pauza")
	tl("Pauza",186,null)
	tl("Pokračovat",268,jizda,true)
	tl("Znovu",340,start)
	tl("Do menu",412,menu)

func konec(proc):
	duvod = proc
	data.rekord = maxi(data.rekord,int(metry))
	uloz()
	if data.vibrace and OS.has_feature("mobile"): Input.vibrate_handheld(90)
	if energie <= 0 and data.mince >= 100:
		okno("dobiti")
		tl(proc,227,null)
		tl("Pokračovat za 100 mincí",315,dobit,true)
		tl("Ukončit",388,vysledky)
	else: vysledky()

func dobit():
	data.mince -= 100
	uloz()
	energie = 100
	jizda()

func vysledky():
	okno("vysledky")
	tl(duvod,173,null)
	tl("%d m   ·   +%d mincí"%[metry,zisk],248,null)
	tl("Ještě jednou",345,start,true)
	tl("Do menu",419,menu)

func _input(e):
	if stav != "hra":return
	if e.is_action_pressed("ui_cancel"):pauza()
	if e.is_action_pressed("ui_left"):pruh = maxi(-1,pruh-1)
	if e.is_action_pressed("ui_right"):pruh = mini(1,pruh+1)
	if e is InputEventScreenTouch:
		if e.pressed:start_x = e.position.x
		elif absf(e.position.x-start_x)>24:pruh = clampi(pruh+signi(int(e.position.x-start_x)),-1,1)

func predmet(n,x,y,z):
	var o = model(n,Vector3(x,y,z),self)
	o.add_to_group("predmet")
	o.set_meta("typ",n)

func _process(dt):
	if stav != "hra":return
	var krok = minf(dt,0.08)*(15 if data.rychle else 10)
	metry += krok
	energie -= krok*0.28
	hrac.position.x = move_toward(hrac.position.x,pruh*3,dt*12)
	hrac.rotation.z = (hrac.position.x-pruh*3)*0.065
	kamera.position = Vector3(hrac.position.x*0.82,2.51,3.44)
	kamera.look_at(Vector3(hrac.position.x*0.82,1.23,-3.6))
	for o in svet.get_children():
		o.position.z += krok
		if o.position.z>18:o.position.z -= 144
	while dalsi<metry+90:
		var x = randi_range(-1,1)
		var y = (x+2)%3-1
		predmet(["Auto","Taxi","Mini","Kuzel","Zataras"].pick_random(),x*3,0,metry-dalsi)
		predmet("Baterie" if int(dalsi)%100==0 else "Mince",y*3,1,metry-dalsi)
		dalsi += 20
	for o in get_tree().get_nodes_in_group("predmet"):
		if o.is_queued_for_deletion():continue
		o.position.z += krok
		var n = o.get_meta("typ")
		var bonus = n in ["Mince","Baterie"]
		if bonus:o.rotation.y += dt*2
		if o.position.z>6:o.queue_free()
		elif absf(o.position.z)<(1.95 if n in ["Auto","Taxi","Mini"] else 0.69) and absf(hrac.position.x-o.position.x)<1.07:
			if n=="Mince":
				zisk += 1
				data.mince += 1
			elif n=="Baterie":
				baterie += 1
				energie = minf(100,energie+34)
			else:
				konec("Náraz!")
				return
			o.queue_free()
	info.text = "%d m   ·   %d mincí   ·   %d %%"%[metry,zisk,ceil(energie)]
	if energie<=0:konec("Vybitá baterie!")
