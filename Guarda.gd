extends CharacterBody2D

enum Estado { PATRULHAR, PERSEGUIR, ATACAR, PROCURAR }
enum Direcao { BAIXO, CIMA, ESQUERDA, DIREITA }

const NOME_ESTADO := {
	Estado.PATRULHAR: "patrulhar",
	Estado.PERSEGUIR: "perseguir",
	Estado.ATACAR: "atacar",
	Estado.PROCURAR: "procurar",
}
const NOME_DIRECAO := {
	Direcao.BAIXO: "baixo",
	Direcao.CIMA: "cima",
	Direcao.ESQUERDA: "esquerda",
	Direcao.DIREITA: "direita",
}

@export var speed: float = 120.0
@export var vision_radius: float = 250.0
@export var attack_radius: float = 60.0
@export var tempo_procura: float = 3.0
@export var patrol_root: Node2D  

@export_group("Steering")
@export var forca_max: float = 400.0
@export var raio_chegada: float = 120.0
@export var raio_separacao: float = 60.0
@export var peso_separacao: float = 1.5
@export var margem: float = 24.0  

@onready var sprite: AnimatedSprite2D = $Guarda_Sprite2D

var patrol_points: Array[Vector2] = []
var estado: Estado = Estado.PATRULHAR
var direcao_olhando: Direcao = Direcao.BAIXO
var _player: CharacterBody2D = null
var _patrol_index: int = 0
var _ultima_pos_vista: Vector2
var _timer_procura: float = 0.0

# pathfinding
var _rota: PackedVector2Array = PackedVector2Array()
var _rota_i: int = 0
var _rota_destino: Vector2
var _proxima_consulta_ms: int = 0


func _ready() -> void:
	add_to_group("guardas")
	_player = get_tree().get_first_node_in_group("player") as CharacterBody2D
	_ultima_pos_vista = global_position
	sprite.flip_h = false

	if patrol_root == null:
		push_warning("Guard sem patrol_root — não vai patrulhar.")
	else:
		for ponto in patrol_root.get_children():
			if ponto is Node2D:
				patrol_points.append(ponto.global_position)

	_entrar_estado(estado)


func _physics_process(delta: float) -> void:
	var p := sentir()
	if p["ve_jogador"]:
		_ultima_pos_vista = p["pos_jogador"]

	_verificar_transicoes(p)   # PENSAR: decide se troca de estado
	_executar_estado(delta, p) # AGIR: steering do estado atual
	move_and_slide()
	
	var tela := get_viewport_rect().size
	global_position = global_position.clamp(
		Vector2(margem, margem), tela - Vector2(margem, margem))
		
	_atualizar_direcao(p)      # escolhe para onde o sprite olha




# ----- SENTIR -----
func sentir() -> Dictionary:
	if _player == null:
		return {"ve_jogador": false, "distancia": INF, "pos_jogador": global_position}

	var d := global_position.distance_to(_player.global_position)
	return {
		"ve_jogador": d <= vision_radius and tem_linha_de_visao(),
		"distancia": d,
		"pos_jogador": _player.global_position,
	}


func tem_linha_de_visao() -> bool:
	if _player == null:
		return false
	var space := get_world_2d().direct_space_state
	var query := PhysicsRayQueryParameters2D.create(
		global_position, _player.global_position)
	query.exclude = [get_rid()]
	var hit := space.intersect_ray(query)
	return hit.is_empty() or hit["collider"] == _player


# ---------- FSM: TRANSIÇÕES ----------
func _verificar_transicoes(p: Dictionary) -> void:
	match estado:
		Estado.PATRULHAR:
			if p["ve_jogador"]:
				_mudar_estado(Estado.PERSEGUIR)

		Estado.PERSEGUIR:
			if not p["ve_jogador"]:
				_mudar_estado(Estado.PROCURAR)
			elif p["distancia"] <= attack_radius:
				_mudar_estado(Estado.ATACAR)

		Estado.ATACAR:
			if not p["ve_jogador"]:
				_mudar_estado(Estado.PROCURAR)
			elif p["distancia"] > attack_radius:
				_mudar_estado(Estado.PERSEGUIR)

		Estado.PROCURAR:
			if p["ve_jogador"]:
				_mudar_estado(Estado.PERSEGUIR)
			elif _timer_procura <= 0.0:
				_mudar_estado(Estado.PATRULHAR)


func _mudar_estado(novo: Estado) -> void:
	if novo == estado:
		return
	estado = novo
	_rota = PackedVector2Array()  # a rota do estado anterior não vale mais
	_entrar_estado(novo)


# ---------- FSM: AO ENTRAR NO ESTADO ----------
func _entrar_estado(e: Estado) -> void:
	if e == Estado.PROCURAR:
		_timer_procura = tempo_procura
	# no ATACAR é aqui que dispararia o efeito/dano do ataque
	_tocar_animacao(false)


# ---------- FSM: COMPORTAMENTO DO ESTADO ----------
func _executar_estado(delta: float, _p: Dictionary) -> void:
	var forca := Vector2.ZERO

	match estado:
		Estado.PATRULHAR:
			forca = _forca_patrulha()
		Estado.PERSEGUIR:
			forca = pursuit(_player)  # tem linha de visão: reta basta
		Estado.ATACAR:
			forca = -velocity  # quer velocidade zero: freia
		Estado.PROCURAR:
			forca = _forca_rota(_ultima_pos_vista)
			var fim := _ultima_pos_vista
			if not _rota.is_empty():
				fim = _rota[_rota.size() - 1]
			# conta o tempo ao chegar, ou se não existe rota (destino isolado)
			if _rota.is_empty() or global_position.distance_to(fim) < 12.0:
				_timer_procura -= delta

	forca += separacao() * peso_separacao

	# integração: a força muda a velocidade aos poucos
	var aceleracao := forca.limit_length(forca_max)
	velocity = (velocity + aceleracao * delta).limit_length(speed)


func _forca_patrulha() -> Vector2:
	if patrol_points.is_empty():
		return -velocity

	var alvo: Vector2 = patrol_points[_patrol_index]
	if global_position.distance_to(alvo) < 16.0:
		_patrol_index = (_patrol_index + 1) % patrol_points.size()
		alvo = patrol_points[_patrol_index]
	return _forca_rota(alvo)


# ---------- ANIMAÇÃO / DIREÇÃO ----------
func _atualizar_direcao(p: Dictionary) -> void:
	var olhar := Vector2.ZERO

	if estado == Estado.ATACAR:
		olhar = p["pos_jogador"] - global_position  # parado: encara o jogador
	elif velocity.length() > 10.0:
		olhar = velocity  # em movimento: olha para onde anda

	if olhar.is_zero_approx():
		return  # sem motivo para virar: mantém a direção

	var nova := _direcao_de(olhar)
	if nova != direcao_olhando:
		direcao_olhando = nova
		_tocar_animacao(true)  # só virou: mantém o ponto do ciclo de passos


func _direcao_de(vetor: Vector2) -> Direcao:
	# pequena histerese: evita tremer entre eixos nas diagonais
	var horizontal_agora := direcao_olhando == Direcao.ESQUERDA \
			or direcao_olhando == Direcao.DIREITA
	var fator := 1.2
	var usar_horizontal: bool
	if horizontal_agora:
		usar_horizontal = absf(vetor.x) * fator >= absf(vetor.y)
	else:
		usar_horizontal = absf(vetor.x) > absf(vetor.y) * fator

	if usar_horizontal:
		return Direcao.DIREITA if vetor.x > 0 else Direcao.ESQUERDA
	return Direcao.BAIXO if vetor.y > 0 else Direcao.CIMA


func _tocar_animacao(manter_progresso: bool) -> void:
	var frames := sprite.sprite_frames
	if frames == null:
		return

	var nome: String = NOME_ESTADO[estado] + "_" + NOME_DIRECAO[direcao_olhando]
	if not frames.has_animation(nome):
		return  # ainda não desenhada: mantém a que estava tocando

	var quadro := sprite.frame
	var progresso := sprite.frame_progress
	sprite.play(nome)

	if manter_progresso and quadro < frames.get_frame_count(nome):
		sprite.set_frame_and_progress(quadro, progresso)


# ---------- PATHFINDING (navmesh) ----------
func _planejar(destino: Vector2) -> void:
	var mapa := get_world_2d().navigation_map
	_rota = NavigationServer2D.map_get_path(mapa, global_position, destino, true)
	_rota_i = 0
	_rota_destino = destino


func _forca_rota(destino: Vector2) -> Vector2:
	var precisa := _rota.is_empty() or _rota_destino.distance_to(destino) > 24.0
	if precisa and Time.get_ticks_msec() >= _proxima_consulta_ms:
		_planejar(destino)
		if _rota.is_empty():
			_proxima_consulta_ms = Time.get_ticks_msec() + 500

	# sem rota: vai em linha reta
	if _rota.is_empty():
		return seek(destino)

	# avança para o próximo ponto ao chegar perto do atual
	while _rota_i < _rota.size() - 1 \
			and global_position.distance_to(_rota[_rota_i]) < 16.0:
		_rota_i += 1

	var alvo := _rota[_rota_i]
	var ultimo := _rota_i == _rota.size() - 1
	return arrive(alvo) if ultimo else seek(alvo)


# ---------- STEERING ----------
func seek(destino: Vector2) -> Vector2:
	var desejada := (destino - global_position).normalized() * speed
	return desejada - velocity


func arrive(destino: Vector2) -> Vector2:
	var direcao := destino - global_position
	var rapidez := speed * minf(direcao.length() / raio_chegada, 1.0)
	var desejada := direcao.normalized() * rapidez
	return desejada - velocity


func pursuit(alvo: CharacterBody2D) -> Vector2:
	if alvo == null:
		return Vector2.ZERO
	var direcao := alvo.global_position - global_position
	var tempo := minf(direcao.length() / speed, 1.5)
	var futuro := alvo.global_position + alvo.velocity * tempo
	return seek(futuro)


func separacao() -> Vector2:
	var direcao := Vector2.ZERO
	for outro in get_tree().get_nodes_in_group("guardas"):
		if outro == self:
			continue
		var longe: Vector2 = global_position - outro.global_position
		if longe.length_squared() > 0 and longe.length() < raio_separacao:
			direcao += longe / longe.length_squared()
	if direcao.is_zero_approx():
		return Vector2.ZERO
	return direcao.normalized() * speed - velocity
