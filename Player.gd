extends CharacterBody2D

enum Estado { PARADO, ANDANDO }
enum Direcao { BAIXO, CIMA, ESQUERDA, DIREITA }

const NOME_ESTADO := {
	Estado.PARADO: "parado",
	Estado.ANDANDO: "andando",
}
const NOME_DIRECAO := {
	Direcao.BAIXO: "baixo",
	Direcao.CIMA: "cima",
	Direcao.ESQUERDA: "esquerda",
	Direcao.DIREITA: "direita",
}

@export var speed: float = 200.0
@export var margem: float = 24.0 

@onready var sprite: AnimatedSprite2D = $Player_Sprite2D

var estado: Estado = Estado.PARADO
var direcao_olhando: Direcao = Direcao.BAIXO


func _ready() -> void:
	add_to_group("player")
	sprite.flip_h = false
	_tocar_animacao(false)


func _physics_process(_delta: float) -> void:
	var direction := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	velocity = direction * speed
	move_and_slide()
	
	var tela := get_viewport_rect().size
	global_position = global_position.clamp(
		Vector2(margem, margem), tela - Vector2(margem, margem))

	# transição de estado
	var novo_estado := Estado.ANDANDO if direction != Vector2.ZERO else Estado.PARADO

	# direção: só muda enquanto há movimento
	var nova_direcao := direcao_olhando
	if direction != Vector2.ZERO:
		if absf(direction.x) >= absf(direction.y):
			nova_direcao = Direcao.DIREITA if direction.x > 0 else Direcao.ESQUERDA
		else:
			nova_direcao = Direcao.BAIXO if direction.y > 0 else Direcao.CIMA

	var mudou_estado := novo_estado != estado
	var mudou_direcao := nova_direcao != direcao_olhando

	if mudou_estado or mudou_direcao:
		estado = novo_estado
		direcao_olhando = nova_direcao
		# se só virou de direção andando, mantém o ponto do ciclo de passos
		_tocar_animacao(mudou_direcao and not mudou_estado and estado == Estado.ANDANDO)


func _tocar_animacao(manter_progresso: bool) -> void:
	var frames := sprite.sprite_frames
	if frames == null:
		return

	var dir: String = NOME_DIRECAO[direcao_olhando]
	var nome: String = NOME_ESTADO[estado] + "_" + dir

	if not frames.has_animation(nome):
		# sem animação de parado: congela no 1º quadro do andando da mesma direção
		var alternativa := "andando_" + dir
		if estado == Estado.PARADO and frames.has_animation(alternativa):
			sprite.animation = alternativa
			sprite.stop()
			sprite.frame = 0
		return

	var quadro := sprite.frame
	var progresso := sprite.frame_progress
	sprite.play(nome)

	if manter_progresso and quadro < frames.get_frame_count(nome):
		sprite.set_frame_and_progress(quadro, progresso)
