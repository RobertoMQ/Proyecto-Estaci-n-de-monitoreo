; ============================================================
; Estacion de monitoreo (USB) - version hibrida C + MASM
; Modulo MASM x86 de 32 bits (convencion C / cdecl)
; Responsabilidad: registros, operaciones de bits, instrucciones
; de cadena y formato de texto. No llama a la API de Windows.
; ============================================================
.386
.model flat, c

.data
msgDetectada    BYTE "USB detectada: ",0
msgLectura      BYTE "Lectura ",0
msgDosPuntos    BYTE ": ",0
msgGradosC      BYTE " C",0
claveSitio      BYTE "SITIO=",0
claveIntervalo  BYTE "INTERVALO_MS=",0
encabezadoRes   BYTE "sitio,numero,temperatura_c",0Dh,0Ah,0

.code

; ------------------------------------------------------------
; Procedimientos internos (convencion por registros)
; ------------------------------------------------------------

; CopiarCadena: ESI = origen, EDI = destino (EDI queda al final, sin el nulo)
CopiarCadena PROC PRIVATE
copiando:
    mov al, [esi]
    cmp al, 0
    je finCopia
    mov [edi], al
    inc esi
    inc edi
    jmp copiando
finCopia:
    ret
CopiarCadena ENDP

; EscribirNumero: EAX = numero, EDI = destino (EDI avanza)
EscribirNumero PROC PRIVATE
    push ebx
    push ecx
    push edx
    mov ebx, 10
    xor ecx, ecx
dividir:
    xor edx, edx
    div ebx
    push edx
    inc ecx
    test eax, eax
    jnz dividir
sacarDigitos:
    pop edx
    add dl, '0'
    mov [edi], dl
    inc edi
    loop sacarDigitos
    pop edx
    pop ecx
    pop ebx
    ret
EscribirNumero ENDP

; BuscarClave: ESI = texto, EDI = clave
; Regresa ESI despues de la clave, o 0 si no existe
BuscarClave PROC PRIVATE
    push ebx
    push edx
siguientePos:
    cmp BYTE PTR [esi], 0
    je noEncontrada
    mov ebx, esi
    mov edx, edi
comparar:
    mov al, [edx]
    cmp al, 0
    je encontrada
    cmp al, [ebx]
    jne avanzarPos
    inc edx
    inc ebx
    jmp comparar
avanzarPos:
    inc esi
    jmp siguientePos
encontrada:
    mov esi, ebx
    jmp salirBusqueda
noEncontrada:
    xor esi, esi
salirBusqueda:
    pop edx
    pop ebx
    ret
BuscarClave ENDP

; ------------------------------------------------------------
; Deteccion de unidades (operaciones de bits)
; ------------------------------------------------------------

; unsigned int unidades_nuevas(unsigned int actuales, unsigned int previas)
; Regresa actuales AND (NOT previas)
unidades_nuevas PROC, actuales:DWORD, previas:DWORD
    mov eax, previas
    not eax
    and eax, actuales
    ret
unidades_nuevas ENDP

; int unidad_presente(unsigned int mascara, int indice)
; Regresa 1 si el bit 'indice' de la mascara esta encendido
unidad_presente PROC, mascara:DWORD, indice:DWORD
    mov edx, mascara
    mov ecx, indice
    xor eax, eax
    bt edx, ecx
    setc al
    ret
unidad_presente ENDP

; int siguiente_unidad(unsigned int mascara, int desde)
; Regresa el indice del primer bit encendido a partir de 'desde' (0 a 25), o -1
siguiente_unidad PROC, mascara:DWORD, desde:DWORD
    mov edx, mascara
    mov ecx, desde
buscarBit:
    cmp ecx, 26
    jae ningunaUnidad
    bt edx, ecx
    jc unidadHallada
    inc ecx
    jmp buscarBit
unidadHallada:
    mov eax, ecx
    ret
ningunaUnidad:
    mov eax, -1
    ret
siguiente_unidad ENDP

; void ruta_unidad(char *destino, int indice, const char *nombre)
; Arma "X:\nombre" con la letra de la unidad (A + indice)
ruta_unidad PROC USES esi edi, destino:PTR BYTE, indice:DWORD, nombre:PTR BYTE
    mov edi, destino
    mov eax, indice
    add al, 'A'
    mov [edi], al
    mov BYTE PTR [edi + 1], ':'
    mov BYTE PTR [edi + 2], '\'
    add edi, 3
    mov esi, nombre
    call CopiarCadena
    mov BYTE PTR [edi], 0
    ret
ruta_unidad ENDP

; ------------------------------------------------------------
; Perfil sensor.ini
; ------------------------------------------------------------

; int perfil_leer(const char *texto, char *sitio, int *intervalo)
; Regresa 1 si el perfil es valido (SITIO e INTERVALO_MS > 0), 0 si no
perfil_leer PROC USES esi edi ebx, texto:PTR BYTE, sitioDest:PTR BYTE, intervaloDest:PTR DWORD
    mov esi, texto
    mov edi, OFFSET claveSitio
    call BuscarClave
    test esi, esi
    jz perfilMalo
    mov edi, sitioDest
    xor ecx, ecx
copiaSitio:
    mov al, [esi]
    cmp al, 0Dh
    jbe finSitio
    cmp ecx, 63
    jae finSitio
    mov [edi], al
    inc edi
    inc esi
    inc ecx
    jmp copiaSitio
finSitio:
    mov BYTE PTR [edi], 0
    test ecx, ecx
    jz perfilMalo

    mov esi, texto
    mov edi, OFFSET claveIntervalo
    call BuscarClave
    test esi, esi
    jz perfilMalo
    xor eax, eax
leerDigito:
    movzx edx, BYTE PTR [esi]
    sub edx, '0'
    cmp edx, 9
    ja finIntervalo
    imul eax, eax, 10
    add eax, edx
    inc esi
    jmp leerDigito
finIntervalo:
    test eax, eax
    jz perfilMalo
    mov edi, intervaloDest
    mov [edi], eax
    mov eax, 1
    ret
perfilMalo:
    xor eax, eax
    ret
perfil_leer ENDP

; ------------------------------------------------------------
; Archivo lecturas.csv
; ------------------------------------------------------------

; int csv_inicio(const char *texto)
; Regresa el desplazamiento de la primera fila (despues del encabezado)
csv_inicio PROC USES esi, texto:PTR BYTE
    mov esi, texto
saltarEncabezado:
    mov al, [esi]
    cmp al, 0
    je encabezadoListo
    inc esi
    cmp al, 0Ah
    jne saltarEncabezado
encabezadoListo:
    mov eax, esi
    sub eax, texto
    ret
csv_inicio ENDP

; int csv_siguiente(const char *texto, int pos, char *temp)
; Copia la siguiente temperatura (como texto) a 'temp'.
; Regresa el nuevo desplazamiento, o -1 si ya no hay mas filas
csv_siguiente PROC USES esi edi, texto:PTR BYTE, pos:DWORD, temp:PTR BYTE
    mov esi, texto
    add esi, pos
saltarVacios:
    mov al, [esi]
    cmp al, 0Dh
    je avanzarVacio
    cmp al, 0Ah
    je avanzarVacio
    cmp al, ' '
    jne hayDato
avanzarVacio:
    inc esi
    jmp saltarVacios
hayDato:
    cmp al, 0
    je sinMasFilas
    mov edi, temp
    xor ecx, ecx
copiarToken:
    mov al, [esi]
    cmp al, 0Dh
    je tokenListo
    cmp al, 0Ah
    je tokenListo
    cmp al, 0
    je tokenListo
    cmp ecx, 20
    jae omitirCaracter
    mov [edi], al
    inc edi
    inc ecx
omitirCaracter:
    inc esi
    jmp copiarToken
tokenListo:
    mov BYTE PTR [edi], 0
    mov eax, esi
    sub eax, texto
    ret
sinMasFilas:
    mov eax, -1
    ret
csv_siguiente ENDP

; ------------------------------------------------------------
; Formato de mensajes y de resultados.csv
; ------------------------------------------------------------

; int encabezado_resultados(char *destino)
; Escribe "sitio,numero,temperatura_c\r\n"; regresa los bytes escritos
encabezado_resultados PROC USES esi edi, destino:PTR BYTE
    mov edi, destino
    mov esi, OFFSET encabezadoRes
    call CopiarCadena
    mov BYTE PTR [edi], 0
    mov eax, edi
    sub eax, destino
    ret
encabezado_resultados ENDP

; void formato_detectada(char *destino, const char *sitio)
; Arma "USB detectada: sitio"
formato_detectada PROC USES esi edi, destino:PTR BYTE, sitioOrigen:PTR BYTE
    mov edi, destino
    mov esi, OFFSET msgDetectada
    call CopiarCadena
    mov esi, sitioOrigen
    call CopiarCadena
    mov BYTE PTR [edi], 0
    ret
formato_detectada ENDP

; void formato_lectura(char *destino, int numero, const char *temp)
; Arma "Lectura n: temp C"
formato_lectura PROC USES esi edi, destino:PTR BYTE, numero:DWORD, tempOrigen:PTR BYTE
    mov edi, destino
    mov esi, OFFSET msgLectura
    call CopiarCadena
    mov eax, numero
    call EscribirNumero
    mov esi, OFFSET msgDosPuntos
    call CopiarCadena
    mov esi, tempOrigen
    call CopiarCadena
    mov esi, OFFSET msgGradosC
    call CopiarCadena
    mov BYTE PTR [edi], 0
    ret
formato_lectura ENDP

; int formato_fila(char *destino, const char *sitio, int numero, const char *temp)
; Escribe "sitio,numero,temp\r\n"; regresa los bytes escritos
formato_fila PROC USES esi edi, destino:PTR BYTE, sitioOrigen:PTR BYTE, numero:DWORD, tempOrigen:PTR BYTE
    mov edi, destino
    mov esi, sitioOrigen
    call CopiarCadena
    mov BYTE PTR [edi], ','
    inc edi
    mov eax, numero
    call EscribirNumero
    mov BYTE PTR [edi], ','
    inc edi
    mov esi, tempOrigen
    call CopiarCadena
    mov BYTE PTR [edi], 0Dh
    mov BYTE PTR [edi + 1], 0Ah
    add edi, 2
    mov eax, edi
    sub eax, destino
    ret
formato_fila ENDP

END