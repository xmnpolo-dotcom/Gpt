extends SceneTree

const MAX_STARTUP_MS := 900000

func _initialize() -> void:
    call_deferred("_run_full_startup_test")

func _run_full_startup_test() -> void:
    var packed := load("res://main.tscn") as PackedScene
    if packed == null:
        push_error("No se pudo cargar main.tscn.")
        quit(1)
        return

    var game := packed.instantiate()
    root.add_child(game)
    var started := Time.get_ticks_msec()
    var last_progress := -1.0

    while Time.get_ticks_msec() - started < MAX_STARTUP_MS:
        await process_frame
        if not is_instance_valid(game):
            push_error("La escena principal se liberó antes de completar el arranque.")
            quit(1)
            return

        var bar := game.get("loading_bar") as ProgressBar
        if bar != null and absf(bar.value - last_progress) >= 1.0:
            last_progress = bar.value
            print("VitaVehicle startup: %.1f%%" % last_progress)

        var loading := game.get("loading_layer") as CanvasLayer
        if not is_instance_valid(loading):
            if game.get("car") == null:
                push_error("La carga terminó sin crear el vehículo.")
                quit(1)
                return
            if last_progress < 99.9:
                push_error("La pantalla se cerró sin alcanzar el 100%%.")
                quit(1)
                return
            print("VitaVehicle full startup smoke test passed.")
            quit(0)
            return

    push_error("Timeout en el arranque completo. Último progreso: %.1f%%" % last_progress)
    quit(1)
