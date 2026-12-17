unit uAdmin;

{ NDVICam Admin para Android (RAD Studio 12.1, FireMonkey). La misma app que la de iPhone:
    Fotos      -> galeria de PocketBase, tomar foto, editar, compartir y borrar.
    Comando    -> ventana 1 del profesor: comandos de la terminal de la Pi.
    Almacen    -> ventana 2: copia local en la Pi.
    PocketBase -> ventana 3: como se guarda cada registro.
    Ajustes    -> conexion, estado de la Pi, camara, tomas programadas, Wi-Fi, hora, nombre y sistema.
  Habla con los endpoints /api/ndvicam/* de la Pi (pb_hooks/ndvicam_ajustes.js) y con las colecciones capturas y programas.
  Toda la interfaz se arma en codigo para que el .fmx sea minimo. }

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Math, System.JSON, System.Threading,
  System.Net.HttpClient, System.Net.URLClient, System.Generics.Collections, System.IOUtils, System.IniFiles,
  System.DateUtils, System.StrUtils,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.StdCtrls, FMX.Edit, FMX.Layouts, FMX.Objects,
  FMX.Controls.Presentation, FMX.TabControl, FMX.ListBox, FMX.SpinBox, FMX.DialogService, FMX.Platform,
  FMX.MediaLibrary, FMX.VirtualKeyboard, FMX.Dialogs;

type
  // Guarda un procedimiento anonimo para usarlo como OnClick/OnSwitch (los eventos de FMX son metodos).
  TManejador = class(TComponent)
  public
    Proc: TProc;
    procedure Disparar(Sender: TObject);
  end;

  // Una "ventana" de las 3 del profesor: tarjeta con titulo, aviso de novedad y texto tipo terminal.
  TVentana = class
  public
    Marco: TRectangle;
    Cabecera: TLayout;
    Aviso: TRectangle;
    Scroll: TVertScrollBox;
    Texto: TLabel;
    AvisoHasta: TDateTime;
    procedure Escribir(const S: string; AlFinal: Boolean = False);
    procedure MarcarNuevo;
  end;

  TFoto = record
    Id, Sesion, Parcela, Notas, Creada, Rgb, Ir, Dispositivo: string;
    Secuencia: Integer;
  end;

  TRedCercana = record
    Ssid: string;
    Senal: Integer;
    Segura: Boolean;
  end;

  TFormAdmin = class(TForm)
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormKeyUp(Sender: TObject; var Key: Word; var KeyChar: WideChar; Shift: TShiftState);
  private
    Tabs: TTabControl;
    // Barra de pestañas propia (la del estilo de FMX sale blanca): un boton por pestaña.
    Barra: TRectangle;
    FBotonTab: array[0..4] of TRectangle;
    FMarcaTab: array[0..4] of TRectangle;
    FIconoTab, FTextoTab: array[0..4] of TLabel;
    FItemTab: array[0..4] of TTabItem;
    TabFotos, TabComando, TabAlmacen, TabPB, TabAjustes: TTabItem;
    // Fotos
    LbFotos: TLabel;
    FotosScroll: TVertScrollBox;
    FotosGrid: TGridLayout;
    LbSinFotos: TLabel;
    BtMas: TButton;
    FFotos: TArray<TFoto>;
    FTotalFotos: Integer;
    FCache: TObjectDictionary<string, TBitmap>;   // miniaturas ya bajadas
    FImagenes: TList<TImage>;                      // imagenes esperando su descarga
    FPidiendo: TDictionary<string, Boolean>;
    // Ventanas del profesor
    V1, V2, V3: TVentana;
    EdComando: TEdit;
    SwLimpio: TSwitch;
    FSalida1: TStringList;
    FCarpetas: TArray<string>;
    // Ajustes
    AjustesScroll: TVertScrollBox;
    FAjustes: TJSONObject;
    FCercanas: TArray<TRedCercana>;
    FPantallas: TList<TVertScrollBox>;             // pantallas encimadas abiertas (detalle, camara, wifi...)
    // Aviso flotante
    AvisoRect: TRectangle;
    AvisoTexto: TLabel;
    AvisoHasta: TDateTime;
    // Estado
    Reloj: TTimer;
    FServidor, FCorreo, FToken, FEstado: string;
    FOcupado2, FOcupado3, FOcupadoLog, FLogLimpio: Boolean;
    FTotalPB, FParesPi, FLogDesde: Integer;
    FLogHasta: TDateTime;
    // utilidades de interfaz
    function Manejar(Dueno: TComponent; const P: TProc): TNotifyEvent;
    procedure Apilar(C: TControl; Padre: TFmxObject; Arriba: Single = 6);
    function Seccion(P: TFmxObject; const T: string): TLabel;
    function Texto(P: TFmxObject; const T: string; Color: TAlphaColor = $FFA3B8AD; Tam: Single = 13): TLabel;
    function Fila(P: TFmxObject; const Titulo, Valor: string): TRectangle;
    function Boton(P: TFmxObject; const T: string; const Clic: TProc; Rojo: Boolean = False): TButton;
    function Campo(P: TFmxObject; const Prompt, Valor: string): TEdit;
    function Numero(P: TFmxObject; const Titulo: string; Min, Max, Valor: Integer; Paso: Integer = 1): TSpinBox;
    function Interruptor(P: TFmxObject; const Titulo: string; Valor: Boolean): TSwitch;
    function Lista(P: TFmxObject; const Titulo: string; const Opciones: array of string; Indice: Integer): TComboBox;
    function NuevaVentana(Padre: TFmxObject; const ATitulo, AAviso: string): TVentana;
    function NuevaPantalla(Padre: TFmxObject; const Titulo: string): TVertScrollBox;
    procedure CerrarPantalla(C: TVertScrollBox);
    procedure Limpiar(C: TVertScrollBox);
    procedure Avisar(const S: string; Error: Boolean = False);
    procedure Confirmar(const Pregunta: string; const Si: TProc);
    procedure OcultarTeclado;
    procedure ConstruirBarra;
    procedure IrA(Indice: Integer);
    // red
    procedure Api(const Metodo, Ruta, Cuerpo: string; const Fin: TProc<Integer, string>);
    procedure Accion(const Metodo, Ruta, Cuerpo, Exito: string; const Despues: TProc = nil);
    function ErrorDe(Codigo: Integer; const Resp: string): string;
    procedure PonerImagen(Img: TImage; const Url: string; Miniatura: Boolean);
    procedure QuitarImagenes(Tag: NativeInt);
    function UrlArchivo(const Id, Archivo: string; Miniatura: Boolean): string;
    // sesion
    procedure LeerIni;
    procedure GuardarIni;
    procedure Conectar(const Servidor, Correo, Clave: string);
    procedure CerrarSesion(const Motivo: string);
    function PromptPi: string;
    function Aj(const Ruta: string; const Defecto: string = ''): string;
    // fotos
    procedure ConstruirFotos;
    procedure CargarFotos(Mas: Boolean);
    procedure PintarFotos;
    procedure AgregarTarjeta(const F: TFoto);
    procedure FotosResize(Sender: TObject);
    procedure AbrirDetalle(const F: TFoto);
    procedure AbrirTomarFoto;
    procedure Compartir(Img: TImage);
    // ventanas del profesor
    procedure ConstruirVentanas;
    procedure Tick(Sender: TObject);
    procedure ComandoTecla(Sender: TObject; var Key: Word; var KeyChar: WideChar; Shift: TShiftState);
    procedure EnviarComando;
    procedure EjecutarComando(const Linea: string);
    procedure Agregar1(const S: string);
    procedure MostrarRespuesta(const Resp, Err: string; Limpio: Boolean);
    procedure RefrescarLog;
    procedure RefrescarAlmacen;
    procedure PintarAlmacen(const Resp, Err: string);
    procedure RefrescarPocketBase;
    procedure PintarPocketBase(const Resp, Err: string);
    procedure AbrirBorrarCopias;
    procedure AgregarCopia(C: TVertScrollBox; const Carpeta: string);
    // ajustes
    procedure ConstruirAjustes;
    procedure PedirConstruirAjustes;
    procedure CargarAjustes(const Despues: TProc = nil);
    procedure AccionSistema(const Clave, Pregunta, Exito: string);
    procedure AbrirCamara;
    procedure AbrirProgramas;
    procedure CargarProgramas(C: TVertScrollBox);
    procedure AgregarPrograma(C: TVertScrollBox; P: TJSONValue);
    procedure AbrirNuevoPrograma(Lista: TVertScrollBox);
    procedure AbrirSecuenciaPrueba;
    procedure AbrirWifi;
    procedure ConstruirWifi(C: TVertScrollBox);
    procedure AgregarRedGuardada(C: TVertScrollBox; Id: Integer; const Ssid: string; Actual, Protegida: Boolean);
    procedure AgregarRedCercana(C: TVertScrollBox; const R: TRedCercana; Guardada: Boolean);
    procedure PedirClaveRed(C: TVertScrollBox; const Ssid: string);
    procedure GuardarRed(C: TVertScrollBox; const Ssid, Clave: string);
    procedure AbrirHoraNombre;
  end;

var
  FormAdmin: TFormAdmin;

implementation

{$R *.fmx}

const
  COLOR_FONDO    = $FF0B1410;
  COLOR_CARTA    = $FF12201A;
  COLOR_BORDE    = $FF2D4A3C;
  COLOR_TERM     = $FF050906;
  COLOR_TEXTO    = $FFDCFCE7;
  COLOR_SALIDA   = $FFB9F6C6;
  COLOR_VERDE    = $FF22C55E;
  COLOR_AMARILLO = $FFEAB308;
  COLOR_ROJO     = $FFEF4444;
  COLOR_GRIS     = $FF94A3B8;
  SERVIDOR_POR_DEFECTO = 'http://172.20.10.14:8090';
  MARCA_FIN = '__NDVICAM_FIN__';                  // la Pi la escribe al terminar un comando largo
  ANCHOS: array[0..3] of Integer = (640, 1280, 1920, 2592);
  ALTOS: array[0..3] of Integer = (480, 960, 1440, 1944);
  ZONAS: array[0..8] of string = ('America/Mexico_City', 'America/Monterrey', 'America/Merida', 'America/Cancun',
    'America/Chihuahua', 'America/Mazatlan', 'America/Hermosillo', 'America/Tijuana', 'UTC');
{$IF Defined(MSWINDOWS)}
  FUENTE_MONO = 'Consolas';
{$ELSE}
  FUENTE_MONO = 'monospace';
{$ENDIF}

var
  Cerrando: Boolean = False;  // evita tocar la interfaz desde hilos cuando la app ya se esta cerrando

{ ---------------------------------------------------------------- utilidades }

// Peticion HTTP bloqueante (se llama siempre desde un hilo de fondo).
function Pedir(const Metodo, Url, Token, Cuerpo: string; out Codigo: Integer): string;
var
  Cli: THTTPClient;
  Resp: IHTTPResponse;
  Datos: TStringStream;
  Cab: TNetHeaders;
begin
  Cli := THTTPClient.Create;
  Datos := TStringStream.Create(Cuerpo, TEncoding.UTF8);
  try
    Cli.ConnectionTimeout := 5000;
    Cli.ResponseTimeout := 20000;
    Cab := [TNameValuePair.Create('Content-Type', 'application/json')];
    if Token <> '' then
      Cab := Cab + [TNameValuePair.Create('Authorization', Token)];
    if Metodo = 'POST' then
      Resp := Cli.Post(Url, Datos, nil, Cab)
    else if Metodo = 'PATCH' then
      Resp := Cli.Patch(Url, Datos, nil, Cab)
    else if Metodo = 'DELETE' then
      Resp := Cli.Delete(Url, nil, Cab)
    else
      Resp := Cli.Get(Url, nil, Cab);
    Codigo := Resp.StatusCode;
    Result := Resp.ContentAsString(TEncoding.UTF8);
  finally
    Datos.Free;
    Cli.Free;
  end;
end;

// Baja un archivo (foto). Regresa nil si fallo.
function Bajar(const Url: string): TMemoryStream;
var
  Cli: THTTPClient;
begin
  Result := TMemoryStream.Create;
  Cli := THTTPClient.Create;
  try
    try
      Cli.ConnectionTimeout := 5000;
      Cli.ResponseTimeout := 30000;
      if Cli.Get(Url, Result).StatusCode <> 200 then
        FreeAndNil(Result)
      else
        Result.Position := 0;
    except
      FreeAndNil(Result);
    end;
  finally
    Cli.Free;
  end;
end;

function Tam(Bytes: Int64): string;
begin
  if Bytes < 1024 * 1024 then
    Result := Format('%dK', [Max(1, Bytes div 1024)])
  else
    Result := FormatFloat('0.0', Bytes / 1048576) + 'M';
end;

function Hora: string;
begin
  Result := FormatDateTime('hh:nn:ss', Now);
end;

// "2026-10-20 18:26:34.857Z" (UTC de PocketBase) -> fecha y hora local.
function FechaLocal(const S: string): string;
begin
  try
    Result := FormatDateTime('dd/mm/yyyy hh:nn', ISO8601ToDate(StringReplace(S, ' ', 'T', []), False));
  except
    Result := S;
  end;
end;

{ ---------------------------------------------------------------- TManejador / TVentana }

procedure TManejador.Disparar(Sender: TObject);
begin
  if Assigned(Proc) then
    Proc();
end;

procedure TVentana.Escribir(const S: string; AlFinal: Boolean);
begin
  Texto.Text := S;
  if AlFinal then
  begin
    Scroll.RealignContent;
    Scroll.ViewportPosition := TPointF.Create(0, Max(0, Texto.Height - Scroll.Height + 20));
  end;
end;

procedure TVentana.MarcarNuevo;
begin
  AvisoHasta := Now + EncodeTime(0, 0, 8, 0);
  Aviso.Visible := True;
end;

{ ---------------------------------------------------------------- piezas de interfaz }

function TFormAdmin.Manejar(Dueno: TComponent; const P: TProc): TNotifyEvent;
var
  M: TManejador;
begin
  M := TManejador.Create(Dueno);  // se libera junto con el control
  M.Proc := P;
  Result := M.Disparar;
end;

// Agrega el control al final de una columna (Align Top ordena por posicion Y).
procedure TFormAdmin.Apilar(C: TControl; Padre: TFmxObject; Arriba: Single);
begin
  C.Parent := Padre;
  C.Position.Y := 1E7;
  C.Align := TAlignLayout.Top;
  C.Margins.Top := Arriba;
end;

function TFormAdmin.Seccion(P: TFmxObject; const T: string): TLabel;
begin
  Result := Texto(P, UpperCase(T), COLOR_GRIS, 12);
  Result.Margins.Top := 20;
  Result.TextSettings.Font.Style := [TFontStyle.fsBold];
end;

function TFormAdmin.Texto(P: TFmxObject; const T: string; Color: TAlphaColor; Tam: Single): TLabel;
begin
  Result := TLabel.Create(Self);
  Apilar(Result, P);
  Result.AutoSize := True;
  Result.WordWrap := True;
  Result.StyledSettings := [];
  Result.TextSettings.FontColor := Color;
  Result.TextSettings.Font.Size := Tam;
  Result.Text := T;
end;

function TFormAdmin.Fila(P: TFmxObject; const Titulo, Valor: string): TRectangle;
var
  L1, L2: TLabel;
begin
  Result := TRectangle.Create(Self);
  Apilar(Result, P, 2);
  Result.Height := 42;
  Result.Fill.Color := COLOR_CARTA;
  Result.Stroke.Kind := TBrushKind.None;
  Result.XRadius := 8;
  Result.YRadius := 8;
  Result.Padding.Rect := TRectF.Create(12, 0, 12, 0);
  L1 := TLabel.Create(Self);
  L1.Parent := Result;
  L1.Align := TAlignLayout.Left;
  L1.Width := 130;
  L1.StyledSettings := [];
  L1.TextSettings.FontColor := COLOR_TEXTO;
  L1.TextSettings.Font.Size := 14;
  L1.Text := Titulo;
  L2 := TLabel.Create(Self);
  L2.Parent := Result;
  L2.Align := TAlignLayout.Client;
  L2.StyledSettings := [];
  L2.TextSettings.FontColor := COLOR_GRIS;
  L2.TextSettings.Font.Size := 14;
  L2.TextSettings.HorzAlign := TTextAlign.Trailing;
  L2.Text := IfThen(Valor = '', '-', Valor);
end;

function TFormAdmin.Boton(P: TFmxObject; const T: string; const Clic: TProc; Rojo: Boolean): TButton;
begin
  Result := TButton.Create(Self);
  Apilar(Result, P, 8);
  Result.Height := 46;
  Result.Text := T;
  // El estilo oscuro de Android pinta el texto gris: se fuerza el color para que se lea.
  Result.StyledSettings := Result.StyledSettings - [TStyledSetting.FontColor];
  if Rojo then
    Result.TextSettings.FontColor := COLOR_ROJO
  else
    Result.TextSettings.FontColor := COLOR_TEXTO;
  Result.OnClick := Manejar(Result, Clic);
end;

function TFormAdmin.Campo(P: TFmxObject; const Prompt, Valor: string): TEdit;
begin
  Result := TEdit.Create(Self);
  Apilar(Result, P, 6);
  Result.Height := 44;
  Result.TextPrompt := Prompt;
  Result.Text := Valor;
  Result.StyledSettings := Result.StyledSettings - [TStyledSetting.FontColor];
  Result.TextSettings.FontColor := TAlphaColors.White;
end;

// Etiqueta a la izquierda y control a la derecha, en una tarjeta.
function Renglon(F: TFormAdmin; P: TFmxObject; const Titulo: string; Ancho: Single; out Lugar: TRectangle): TLabel;
begin
  Lugar := TRectangle.Create(F);
  F.Apilar(Lugar, P, 2);
  Lugar.Height := 50;
  Lugar.Fill.Color := COLOR_CARTA;
  Lugar.Stroke.Kind := TBrushKind.None;
  Lugar.XRadius := 8;
  Lugar.YRadius := 8;
  Lugar.Padding.Rect := TRectF.Create(12, 6, 8, 6);
  Result := TLabel.Create(F);
  Result.Parent := Lugar;
  Result.Align := TAlignLayout.Client;
  Result.StyledSettings := [];
  Result.TextSettings.FontColor := COLOR_TEXTO;
  Result.TextSettings.Font.Size := 14;
  Result.Text := Titulo;
end;

function TFormAdmin.Numero(P: TFmxObject; const Titulo: string; Min, Max, Valor: Integer; Paso: Integer): TSpinBox;
var
  R: TRectangle;
begin
  Renglon(Self, P, Titulo, 150, R);
  Result := TSpinBox.Create(Self);
  Result.Parent := R;
  Result.Align := TAlignLayout.Right;
  Result.Width := 150;
  Result.Min := Min;
  Result.Max := Max;
  Result.Increment := Paso;
  Result.StyledSettings := Result.StyledSettings - [TStyledSetting.FontColor];
  Result.TextSettings.FontColor := TAlphaColors.White;
  Result.Value := EnsureRange(Valor, Min, Max);
end;

function TFormAdmin.Interruptor(P: TFmxObject; const Titulo: string; Valor: Boolean): TSwitch;
var
  R: TRectangle;
begin
  Renglon(Self, P, Titulo, 80, R);
  Result := TSwitch.Create(Self);
  Result.Parent := R;
  Result.Align := TAlignLayout.Right;
  Result.Width := 78;
  Result.IsChecked := Valor;
end;

function TFormAdmin.Lista(P: TFmxObject; const Titulo: string; const Opciones: array of string; Indice: Integer): TComboBox;
var
  R: TRectangle;
  S: string;
begin
  Renglon(Self, P, Titulo, 190, R);
  Result := TComboBox.Create(Self);
  Result.Parent := R;
  Result.Align := TAlignLayout.Right;
  Result.Width := 200;
  for S in Opciones do
    Result.Items.Add(S);
  Result.ItemIndex := EnsureRange(Indice, 0, Result.Count - 1);
end;

function TFormAdmin.NuevaVentana(Padre: TFmxObject; const ATitulo, AAviso: string): TVentana;
var
  Titulo, AvisoTexto: TLabel;
  Term: TRectangle;
begin
  Result := TVentana.Create;
  Result.Marco := TRectangle.Create(Self);
  Result.Marco.Parent := Padre;
  Result.Marco.Align := TAlignLayout.Client;
  Result.Marco.Margins.Rect := TRectF.Create(8, 8, 8, 8);
  Result.Marco.Fill.Color := COLOR_CARTA;
  Result.Marco.Stroke.Color := COLOR_BORDE;
  Result.Marco.XRadius := 12;
  Result.Marco.YRadius := 12;
  Result.Marco.Padding.Rect := TRectF.Create(10, 6, 10, 10);

  Result.Cabecera := TLayout.Create(Self);
  Result.Cabecera.Parent := Result.Marco;
  Result.Cabecera.Align := TAlignLayout.Top;
  Result.Cabecera.Height := 34;

  Result.Aviso := TRectangle.Create(Self);
  Result.Aviso.Parent := Result.Cabecera;
  Result.Aviso.Align := TAlignLayout.Right;
  Result.Aviso.Width := 150;
  Result.Aviso.Margins.Rect := TRectF.Create(0, 5, 0, 5);
  Result.Aviso.Fill.Color := COLOR_AMARILLO;
  Result.Aviso.Stroke.Kind := TBrushKind.None;
  Result.Aviso.XRadius := 10;
  Result.Aviso.YRadius := 10;
  Result.Aviso.Visible := False;
  AvisoTexto := TLabel.Create(Self);
  AvisoTexto.Parent := Result.Aviso;
  AvisoTexto.Align := TAlignLayout.Client;
  AvisoTexto.StyledSettings := [];
  AvisoTexto.TextSettings.HorzAlign := TTextAlign.Center;
  AvisoTexto.TextSettings.FontColor := TAlphaColors.Black;
  AvisoTexto.TextSettings.Font.Style := [TFontStyle.fsBold];
  AvisoTexto.TextSettings.Font.Size := 12;
  AvisoTexto.Text := AAviso;

  Titulo := TLabel.Create(Self);
  Titulo.Parent := Result.Cabecera;
  Titulo.Align := TAlignLayout.Client;
  Titulo.StyledSettings := [];
  Titulo.TextSettings.FontColor := TAlphaColors.White;
  Titulo.TextSettings.Font.Style := [TFontStyle.fsBold];
  Titulo.TextSettings.Font.Size := 16;
  Titulo.Text := ATitulo;

  Term := TRectangle.Create(Self);
  Term.Parent := Result.Marco;
  Term.Align := TAlignLayout.Client;
  Term.Fill.Color := COLOR_TERM;
  Term.Stroke.Kind := TBrushKind.None;
  Term.XRadius := 8;
  Term.YRadius := 8;
  Term.Padding.Rect := TRectF.Create(8, 6, 8, 6);

  Result.Scroll := TVertScrollBox.Create(Self);
  Result.Scroll.Parent := Term;
  Result.Scroll.Align := TAlignLayout.Client;

  Result.Texto := TLabel.Create(Self);
  Result.Texto.Parent := Result.Scroll;
  Result.Texto.Align := TAlignLayout.Top;
  Result.Texto.AutoSize := True;
  Result.Texto.WordWrap := True;
  Result.Texto.StyledSettings := [];
  Result.Texto.TextSettings.Font.Family := FUENTE_MONO;
  Result.Texto.TextSettings.Font.Size := 12;
  Result.Texto.TextSettings.FontColor := COLOR_SALIDA;
  Result.Texto.TextSettings.VertAlign := TTextAlign.Leading;
end;

// Pantalla encimada (como las que se abren con ">" en iOS): cabecera con "Atras" y un cuerpo con scroll.
function TFormAdmin.NuevaPantalla(Padre: TFmxObject; const Titulo: string): TVertScrollBox;
var
  Fondo, Cab: TRectangle;
  Bt: TButton;
  Lb: TLabel;
  Cuerpo: TVertScrollBox;
begin
  Fondo := TRectangle.Create(Self);
  Fondo.Parent := Padre;
  Fondo.Align := TAlignLayout.Contents;
  Fondo.Fill.Color := COLOR_FONDO;
  Fondo.Stroke.Kind := TBrushKind.None;
  Fondo.BringToFront;

  Cab := TRectangle.Create(Self);
  Cab.Parent := Fondo;
  Cab.Align := TAlignLayout.Top;
  Cab.Height := 52;
  Cab.Fill.Color := COLOR_CARTA;
  Cab.Stroke.Kind := TBrushKind.None;

  Cuerpo := TVertScrollBox.Create(Self);
  Cuerpo.Parent := Fondo;
  Cuerpo.Align := TAlignLayout.Client;
  Cuerpo.Padding.Rect := TRectF.Create(12, 4, 12, 30);

  Bt := TButton.Create(Self);
  Bt.Parent := Cab;
  Bt.Align := TAlignLayout.Left;
  Bt.Width := 96;
  Bt.Margins.Rect := TRectF.Create(6, 7, 6, 7);
  Bt.Text := '< Atrás';
  Bt.StyledSettings := Bt.StyledSettings - [TStyledSetting.FontColor];
  Bt.TextSettings.FontColor := COLOR_TEXTO;
  Bt.OnClick := Manejar(Bt, procedure begin CerrarPantalla(Cuerpo) end);

  Lb := TLabel.Create(Self);
  Lb.Parent := Cab;
  Lb.Align := TAlignLayout.Client;
  Lb.StyledSettings := [];
  Lb.TextSettings.FontColor := TAlphaColors.White;
  Lb.TextSettings.Font.Style := [TFontStyle.fsBold];
  Lb.TextSettings.Font.Size := 17;
  Lb.Text := Titulo;

  FPantallas.Add(Cuerpo);
  Result := Cuerpo;
end;

procedure TFormAdmin.CerrarPantalla(C: TVertScrollBox);
var
  Fondo: TFmxObject;
begin
  if not FPantallas.Contains(C) then
    Exit;
  FPantallas.Remove(C);
  QuitarImagenes(NativeInt(C));  // las fotos de esa pantalla ya no deben recibir descargas
  Fondo := C.Parent;
  OcultarTeclado;
  // Se libera despues: este metodo suele correr dentro del OnClick de un boton de la misma pantalla.
  TThread.ForceQueue(nil, procedure begin Fondo.Free end);
end;

procedure TFormAdmin.Limpiar(C: TVertScrollBox);
var
  I: Integer;
begin
  for I := C.Content.ChildrenCount - 1 downto 0 do
    C.Content.Children[I].Free;
end;

procedure TFormAdmin.Avisar(const S: string; Error: Boolean);
begin
  AvisoTexto.Text := S;
  if Error then
  begin
    AvisoRect.Fill.Color := COLOR_AMARILLO;
    AvisoTexto.TextSettings.FontColor := TAlphaColors.Black;
  end
  else
  begin
    AvisoRect.Fill.Color := $E622C55E;
    AvisoTexto.TextSettings.FontColor := TAlphaColors.White;
  end;
  AvisoHasta := Now + EncodeTime(0, 0, 4, 0);
  AvisoRect.Visible := True;
  AvisoRect.BringToFront;
end;

procedure TFormAdmin.Confirmar(const Pregunta: string; const Si: TProc);
begin
  TDialogService.MessageDialog(Pregunta, TMsgDlgType.mtConfirmation, [TMsgDlgBtn.mbYes, TMsgDlgBtn.mbNo],
    TMsgDlgBtn.mbNo, 0,
    procedure(const R: TModalResult)
    begin
      if R = mrYes then
        Si();
    end);
end;

procedure TFormAdmin.OcultarTeclado;
var
  Teclado: IFMXVirtualKeyboardService;
begin
  if TPlatformServices.Current.SupportsPlatformService(IFMXVirtualKeyboardService, Teclado) then
    Teclado.HideVirtualKeyboard;
end;

{ ---------------------------------------------------------------- red }

// Corre la peticion en un hilo y llama Fin(codigo, respuesta) en el hilo de la interfaz. Codigo 0 = sin conexion.
procedure TFormAdmin.Api(const Metodo, Ruta, Cuerpo: string; const Fin: TProc<Integer, string>);
var
  Url, Token: string;
begin
  Url := FServidor + Ruta;
  Token := FToken;
  TTask.Run(
    procedure
    var
      Codigo: Integer;
      Resp: string;
    begin
      try
        Resp := Pedir(Metodo, Url, Token, Cuerpo, Codigo);
      except
        on E: Exception do
        begin
          Codigo := 0;
          Resp := E.Message;
        end;
      end;
      TThread.Queue(nil,
        procedure
        begin
          if Cerrando then
            Exit;
          if (Codigo = 401) and (Token <> '') and (Token = FToken) then
            CerrarSesion('La sesión expiró, vuelve a conectarte');
          Fin(Codigo, Resp);
        end);
    end);
end;

function TFormAdmin.ErrorDe(Codigo: Integer; const Resp: string): string;
var
  R: TJSONValue;
begin
  if Codigo = 0 then
    Exit('Sin conexión con la Pi: ' + Resp);
  if Codigo = 401 then
    Exit('Sesión no válida, vuelve a conectarte');
  Result := '';
  R := TJSONObject.ParseJSONValue(Resp);
  try
    if R <> nil then
    begin
      Result := R.GetValue<string>('error', '');
      if (Result = '') and (Codigo >= 400) then
        Result := R.GetValue<string>('message', '');
    end;
  finally
    R.Free;
  end;
  if (Result = '') and (Codigo >= 400) then
    Result := 'La Pi respondió HTTP ' + Codigo.ToString;
end;

// Ejecuta una accion en la Pi y avisa el resultado; Despues corre solo si salio bien.
procedure TFormAdmin.Accion(const Metodo, Ruta, Cuerpo, Exito: string; const Despues: TProc);
begin
  Api(Metodo, Ruta, Cuerpo,
    procedure(Codigo: Integer; Resp: string)
    var
      Msg: string;
    begin
      Msg := ErrorDe(Codigo, Resp);
      if Msg <> '' then
        Avisar(Msg, True)
      else
      begin
        if Exito <> '' then
          Avisar(Exito);
        if Assigned(Despues) then
          Despues();
      end;
    end);
end;

function TFormAdmin.UrlArchivo(const Id, Archivo: string; Miniatura: Boolean): string;
begin
  Result := FServidor + '/api/files/capturas/' + Id + '/' + Archivo;
  if Miniatura then
    Result := Result + '?thumb=640x480';
end;

// Las miniaturas se guardan en cache a 320x240 (en el celular la memoria es poca); las grandes no.
procedure TFormAdmin.PonerImagen(Img: TImage; const Url: string; Miniatura: Boolean);
begin
  Img.TagString := Url;
  if Miniatura and FCache.ContainsKey(Url) then
  begin
    Img.Bitmap.Assign(FCache[Url]);
    Exit;
  end;
  FImagenes.Add(Img);
  if FPidiendo.ContainsKey(Url) then
    Exit;
  FPidiendo.Add(Url, True);
  TTask.Run(
    procedure
    var
      MS: TMemoryStream;
    begin
      MS := Bajar(Url);
      TThread.Queue(nil,
        procedure
        var
          B: TBitmap;
          I: Integer;
        begin
          try
            if Cerrando then
              Exit;
            FPidiendo.Remove(Url);
            if MS = nil then
              Exit;
            B := TBitmap.CreateFromStream(MS);
            for I := FImagenes.Count - 1 downto 0 do
              if FImagenes[I].TagString = Url then
              begin
                FImagenes[I].Bitmap.Assign(B);
                FImagenes.Delete(I);
              end;
            if Miniatura then
            begin
              B.Resize(320, 240);
              FCache.AddOrSetValue(Url, B);
            end
            else
              B.Free;
          finally
            MS.Free;
          end;
        end);
    end);
end;

// Quita de la lista de espera las imagenes con ese Tag (antes de liberarlas).
procedure TFormAdmin.QuitarImagenes(Tag: NativeInt);
var
  I: Integer;
begin
  for I := FImagenes.Count - 1 downto 0 do
    if FImagenes[I].Tag = Tag then
      FImagenes.Delete(I);
end;

{ ---------------------------------------------------------------- formulario }

procedure TFormAdmin.FormCreate(Sender: TObject);

  function Pestana(const T: string): TTabItem;
  var
    Fondo: TRectangle;
  begin
    Result := TTabItem.Create(Tabs);
    Result.Parent := Tabs;
    Result.Text := T;
    // El estilo de la pestaña pinta fondo claro; este rectangulo (el primero, queda atras) lo deja oscuro.
    Fondo := TRectangle.Create(Self);
    Fondo.Parent := Result;
    Fondo.Align := TAlignLayout.Contents;
    Fondo.Fill.Color := COLOR_FONDO;
    Fondo.Stroke.Kind := TBrushKind.None;
    Fondo.HitTest := False;
  end;

begin
  Fill.Kind := TBrushKind.Solid;
  Fill.Color := COLOR_FONDO;
  FSalida1 := TStringList.Create;
  FCache := TObjectDictionary<string, TBitmap>.Create([doOwnsValues]);
  FImagenes := TList<TImage>.Create;
  FPidiendo := TDictionary<string, Boolean>.Create;
  FPantallas := TList<TVertScrollBox>.Create;
  FTotalPB := -1;
  FParesPi := -1;
  LeerIni;

  Tabs := TTabControl.Create(Self);
  Tabs.Parent := Self;
  Tabs.Align := TAlignLayout.Client;
  Tabs.TabPosition := TTabPosition.None;
  TabFotos := Pestana('Fotos');
  TabComando := Pestana('Comando');
  TabAlmacen := Pestana('Almacén');
  TabPB := Pestana('PocketBase');
  TabAjustes := Pestana('Ajustes');
  ConstruirBarra;

  ConstruirFotos;
  ConstruirVentanas;

  AjustesScroll := TVertScrollBox.Create(Self);
  AjustesScroll.Parent := TabAjustes;
  AjustesScroll.Align := TAlignLayout.Client;
  AjustesScroll.Padding.Rect := TRectF.Create(12, 8, 12, 30);

  AvisoRect := TRectangle.Create(Self);
  AvisoRect.Parent := Self;
  AvisoRect.Stroke.Kind := TBrushKind.None;
  AvisoRect.XRadius := 22;
  AvisoRect.YRadius := 22;
  AvisoRect.Padding.Rect := TRectF.Create(14, 4, 14, 4);
  AvisoRect.Visible := False;
  AvisoRect.OnClick := Manejar(AvisoRect, procedure begin AvisoRect.Visible := False end);
  AvisoTexto := TLabel.Create(Self);
  AvisoTexto.Parent := AvisoRect;
  AvisoTexto.Align := TAlignLayout.Client;
  AvisoTexto.HitTest := False;
  AvisoTexto.StyledSettings := [];
  AvisoTexto.WordWrap := True;
  AvisoTexto.TextSettings.HorzAlign := TTextAlign.Center;
  AvisoTexto.TextSettings.Font.Style := [TFontStyle.fsBold];
  AvisoTexto.TextSettings.Font.Size := 13;

  if FToken <> '' then
    FEstado := 'Sesión guardada'
  else
    FEstado := 'Sin conectar';
  ConstruirAjustes;
  if FToken <> '' then
    CargarAjustes(PedirConstruirAjustes)
  else
    IrA(4);  // la primera vez hay que conectarse en Ajustes
  CargarFotos(False);

  Reloj := TTimer.Create(Self);
  Reloj.Interval := 1500;
  Reloj.OnTimer := Tick;
  Reloj.Enabled := True;
  FormResize(nil);
end;

procedure TFormAdmin.FormDestroy(Sender: TObject);
begin
  Cerrando := True;
  Reloj.Enabled := False;
  V1.Free;
  V2.Free;
  V3.Free;
  FSalida1.Free;
  FCache.Free;
  FImagenes.Free;
  FPidiendo.Free;
  FPantallas.Free;
  FAjustes.Free;
end;

procedure TFormAdmin.FormResize(Sender: TObject);
var
  I: Integer;
begin
  if AvisoRect <> nil then
    AvisoRect.SetBounds(16, ClientHeight - 130, ClientWidth - 32, 48);
  if Barra <> nil then
    for I := 0 to High(FBotonTab) do
      if FBotonTab[I] <> nil then
        FBotonTab[I].Width := ClientWidth / Length(FBotonTab);
end;

// Barra de abajo como la de iPhone: fondo oscuro, icono + nombre, la pestaña activa en verde.
procedure TFormAdmin.ConstruirBarra;
const
  ICONOS: array[0..4] of string = (#$25A6, '>_', #$25A4, #$25C9, #$2699);
  NOMBRES: array[0..4] of string = ('Fotos', 'Comando', 'Almacén', 'PocketBase', 'Ajustes');
var
  I: Integer;

  procedure Boton(Indice: Integer);
  var
    B, Marca: TRectangle;
    Icono, Nombre: TLabel;
  begin
    B := TRectangle.Create(Self);
    B.Parent := Barra;
    B.Align := TAlignLayout.Left;
    B.Position.X := Indice * 1000;
    B.Width := 80;
    B.Fill.Kind := TBrushKind.None;
    B.Stroke.Kind := TBrushKind.None;
    B.OnClick := Manejar(B, procedure begin IrA(Indice) end);

    Marca := TRectangle.Create(Self);
    Marca.Parent := B;
    Marca.Align := TAlignLayout.Top;
    Marca.Height := 3;
    Marca.Margins.Rect := TRectF.Create(14, 0, 14, 0);
    Marca.Stroke.Kind := TBrushKind.None;
    Marca.XRadius := 2;
    Marca.YRadius := 2;
    Marca.HitTest := False;

    Nombre := TLabel.Create(Self);
    Nombre.Parent := B;
    Nombre.Align := TAlignLayout.Bottom;
    Nombre.Height := 22;
    Nombre.Margins.Bottom := 6;
    Nombre.HitTest := False;
    Nombre.StyledSettings := [];
    Nombre.TextSettings.HorzAlign := TTextAlign.Center;
    Nombre.TextSettings.Font.Size := 11;
    Nombre.TextSettings.Font.Style := [TFontStyle.fsBold];
    Nombre.Text := NOMBRES[Indice];

    Icono := TLabel.Create(Self);
    Icono.Parent := B;
    Icono.Align := TAlignLayout.Client;
    Icono.HitTest := False;
    Icono.StyledSettings := [];
    Icono.TextSettings.HorzAlign := TTextAlign.Center;
    Icono.TextSettings.Font.Size := 20;
    Icono.TextSettings.Font.Style := [TFontStyle.fsBold];
    Icono.Text := ICONOS[Indice];

    FBotonTab[Indice] := B;
    FMarcaTab[Indice] := Marca;
    FIconoTab[Indice] := Icono;
    FTextoTab[Indice] := Nombre;
  end;

begin
  FItemTab[0] := TabFotos;
  FItemTab[1] := TabComando;
  FItemTab[2] := TabAlmacen;
  FItemTab[3] := TabPB;
  FItemTab[4] := TabAjustes;
  Barra := TRectangle.Create(Self);
  Barra.Parent := Self;
  Barra.Align := TAlignLayout.Bottom;
  Barra.Height := 64;
  Barra.Fill.Color := $FF0F1A15;
  Barra.Stroke.Color := COLOR_BORDE;
  Barra.Sides := [TSide.Top];
  for I := 0 to High(FBotonTab) do
    Boton(I);
  IrA(0);
end;

procedure TFormAdmin.IrA(Indice: Integer);
var
  I: Integer;
  Color: TAlphaColor;
begin
  Tabs.ActiveTab := FItemTab[Indice];
  for I := 0 to High(FBotonTab) do
  begin
    if I = Indice then
      Color := COLOR_VERDE
    else
      Color := COLOR_GRIS;
    FIconoTab[I].TextSettings.FontColor := Color;
    FTextoTab[I].TextSettings.FontColor := Color;
    FMarcaTab[I].Fill.Color := Color;
    FMarcaTab[I].Visible := I = Indice;
  end;
  OcultarTeclado;
end;

// Boton "atras" de Android: cierra la pantalla encimada de hasta arriba en vez de salir de la app.
procedure TFormAdmin.FormKeyUp(Sender: TObject; var Key: Word; var KeyChar: WideChar; Shift: TShiftState);
begin
  if (Key = vkHardwareBack) and (FPantallas.Count > 0) then
  begin
    Key := 0;
    CerrarPantalla(FPantallas.Last);
  end;
end;

{ ---------------------------------------------------------------- sesion }

function RutaIni: string;
begin
  Result := System.IOUtils.TPath.Combine(System.IOUtils.TPath.GetDocumentsPath, 'ndvicam_admin.ini');
end;

procedure TFormAdmin.LeerIni;
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(RutaIni);
  try
    FServidor := Ini.ReadString('pi', 'servidor', SERVIDOR_POR_DEFECTO);
    FCorreo := Ini.ReadString('pi', 'correo', '');
    FToken := Ini.ReadString('pi', 'token', '');   // nunca se guarda la contraseña
    FLogLimpio := Ini.ReadBool('pi', 'limpio', False);
  finally
    Ini.Free;
  end;
end;

procedure TFormAdmin.GuardarIni;
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(RutaIni);
  try
    Ini.WriteString('pi', 'servidor', FServidor);
    Ini.WriteString('pi', 'correo', FCorreo);
    Ini.WriteString('pi', 'token', FToken);
    if SwLimpio <> nil then
      Ini.WriteBool('pi', 'limpio', SwLimpio.IsChecked);
  finally
    Ini.Free;
  end;
end;

procedure TFormAdmin.Conectar(const Servidor, Correo, Clave: string);
var
  J: TJSONObject;
  Cuerpo: string;
begin
  FServidor := Trim(Servidor);
  while FServidor.EndsWith('/') do
    FServidor := FServidor.Remove(FServidor.Length - 1);
  FCorreo := Trim(Correo);
  FToken := '';
  J := TJSONObject.Create;
  try
    J.AddPair('identity', FCorreo);
    J.AddPair('password', Clave);
    Cuerpo := J.ToJSON;
  finally
    J.Free;
  end;
  FEstado := 'Conectando…';
  PedirConstruirAjustes;
  OcultarTeclado;
  Api('POST', '/api/collections/_superusers/auth-with-password', Cuerpo,
    procedure(Codigo: Integer; Resp: string)
    var
      R: TJSONValue;
    begin
      if Codigo = 200 then
      begin
        R := TJSONObject.ParseJSONValue(Resp);
        try
          if R <> nil then
            FToken := R.GetValue<string>('token', '');
        finally
          R.Free;
        end;
      end;
      if FToken <> '' then
      begin
        FEstado := 'Conectado a ' + FServidor;
        GuardarIni;
        CargarAjustes(PedirConstruirAjustes);
        CargarFotos(False);
      end
      else if (Codigo = 400) or (Codigo = 401) then
        FEstado := 'Correo o contraseña incorrectos'
      else
        FEstado := 'No se pudo entrar: ' + ErrorDe(Codigo, Resp);
      PedirConstruirAjustes;
    end);
end;

procedure TFormAdmin.CerrarSesion(const Motivo: string);
begin
  FToken := '';
  FEstado := Motivo;
  GuardarIni;
  PedirConstruirAjustes;
end;

function TFormAdmin.Aj(const Ruta, Defecto: string): string;
begin
  Result := Defecto;
  if FAjustes <> nil then
    Result := FAjustes.GetValue<string>(Ruta, Defecto);
end;

function TFormAdmin.PromptPi: string;
begin
  Result := 'pi@' + Aj('sistema.nombre', 'admin') + ':~/Desktop/NDVIPhotos $ ';
end;

{ ---------------------------------------------------------------- Fotos }

procedure TFormAdmin.ConstruirFotos;
var
  Cab: TLayout;
  Bt: TButton;
begin
  Cab := TLayout.Create(Self);
  Cab.Parent := TabFotos;
  Cab.Align := TAlignLayout.Top;
  Cab.Height := 60;
  Cab.Padding.Rect := TRectF.Create(14, 8, 10, 4);

  Bt := TButton.Create(Self);
  Bt.Parent := Cab;
  Bt.Align := TAlignLayout.Right;
  Bt.Width := 130;
  Bt.Margins.Rect := TRectF.Create(0, 4, 0, 4);
  Bt.Text := 'Tomar foto';
  Bt.StyledSettings := Bt.StyledSettings - [TStyledSetting.FontColor];
  Bt.TextSettings.FontColor := COLOR_TEXTO;
  Bt.OnClick := Manejar(Bt, AbrirTomarFoto);

  LbFotos := TLabel.Create(Self);
  LbFotos.Parent := Cab;
  LbFotos.Align := TAlignLayout.Client;
  LbFotos.StyledSettings := [];
  LbFotos.TextSettings.FontColor := TAlphaColors.White;
  LbFotos.TextSettings.Font.Style := [TFontStyle.fsBold];
  LbFotos.TextSettings.Font.Size := 26;
  LbFotos.Text := 'Fotos';

  FotosScroll := TVertScrollBox.Create(Self);
  FotosScroll.Parent := TabFotos;
  FotosScroll.Align := TAlignLayout.Client;
  FotosScroll.Padding.Rect := TRectF.Create(8, 0, 8, 20);
  FotosScroll.OnResize := FotosResize;

  LbSinFotos := Texto(FotosScroll, 'Sin fotos todavía. Toca "Tomar foto" para capturar el primer par RGB/IR.', COLOR_GRIS, 15);
  LbSinFotos.TextSettings.HorzAlign := TTextAlign.Center;
  LbSinFotos.Margins.Top := 60;

  FotosGrid := TGridLayout.Create(Self);
  Apilar(FotosGrid, FotosScroll, 0);
  FotosGrid.Orientation := TOrientation.Horizontal;

  BtMas := Boton(FotosScroll, 'Cargar más', procedure begin CargarFotos(True) end);
  BtMas.Visible := False;
end;

procedure TFormAdmin.FotosResize(Sender: TObject);
begin
  PintarFotos;
end;

procedure TFormAdmin.CargarFotos(Mas: Boolean);
var
  Pagina: Integer;
begin
  Pagina := 1;
  if Mas then
    Pagina := Length(FFotos) div 40 + 1;
  Api('GET', '/api/collections/capturas/records?sort=-created&perPage=40&page=' + Pagina.ToString, '',
    procedure(Codigo: Integer; Resp: string)
    var
      R, It: TJSONValue;
      Items: TJSONArray;
      Nuevas: TArray<TFoto>;
      F: TFoto;
      I, K: Integer;
      Repetida: Boolean;
    begin
      if Codigo <> 200 then
        Exit;
      R := TJSONObject.ParseJSONValue(Resp);
      if R = nil then
        Exit;
      try
        FTotalFotos := R.GetValue<Integer>('totalItems', 0);
        Items := R.GetValue<TJSONArray>('items', nil);
        if Mas then
          Nuevas := FFotos
        else
          Nuevas := nil;
        if Items <> nil then
          for I := 0 to Items.Count - 1 do
          begin
            It := Items.Items[I];
            F.Id := It.GetValue<string>('id', '');
            F.Sesion := It.GetValue<string>('sesion', '');
            F.Parcela := It.GetValue<string>('parcela', '');
            F.Notas := It.GetValue<string>('notas', '');
            F.Creada := It.GetValue<string>('created', '');
            F.Rgb := It.GetValue<string>('img_rgb', '');
            F.Ir := It.GetValue<string>('img_ir', '');
            F.Dispositivo := It.GetValue<string>('dispositivo', '');
            F.Secuencia := Round(It.GetValue<Double>('secuencia', 0));
            Repetida := False;
            for K := 0 to High(Nuevas) do
              if Nuevas[K].Id = F.Id then
                Repetida := True;
            if not Repetida then
              Nuevas := Nuevas + [F];
          end;
        FFotos := Nuevas;
      finally
        R.Free;
      end;
      PintarFotos;
    end);
end;

procedure TFormAdmin.PintarFotos;
var
  W: Single;
  Columnas, I: Integer;
begin
  if (FotosGrid = nil) or (BtMas = nil) then
    Exit;
  QuitarImagenes(1);
  for I := FotosGrid.ChildrenCount - 1 downto 0 do
    FotosGrid.Children[I].Free;
  W := FotosScroll.Width - 16;
  if W <= 0 then
    Exit;
  Columnas := IfThen(W >= 560, 3, 2);
  FotosGrid.ItemWidth := W / Columnas;
  FotosGrid.ItemHeight := (FotosGrid.ItemWidth - 22) / 2 * 0.75 + 74;
  for I := 0 to High(FFotos) do
    AgregarTarjeta(FFotos[I]);
  FotosGrid.Height := Ceil(Length(FFotos) / Columnas) * FotosGrid.ItemHeight;
  LbFotos.Text := Format('Fotos (%d)', [FTotalFotos]);
  LbSinFotos.Visible := Length(FFotos) = 0;
  BtMas.Visible := Length(FFotos) < FTotalFotos;
  BtMas.Text := Format('Cargar más (%d de %d)', [Length(FFotos), FTotalFotos]);
end;

procedure TFormAdmin.AgregarTarjeta(const F: TFoto);
var
  Card: TRectangle;
  Par: TLayout;
  I1, I2: TImage;
  L1, L2: TLabel;
  Foto: TFoto;

  function Imagen(Alin: TAlignLayout): TImage;
  begin
    Result := TImage.Create(Self);
    Result.Parent := Par;
    Result.Align := Alin;
    Result.Width := (FotosGrid.ItemWidth - 26) / 2;
    Result.WrapMode := TImageWrapMode.Fit;
    Result.HitTest := False;
    Result.Tag := 1;
  end;

  function Etiqueta(const T: string; Color: TAlphaColor; Tam: Single; Negrita: Boolean): TLabel;
  begin
    Result := TLabel.Create(Self);
    Result.Parent := Card;
    Result.Align := TAlignLayout.Bottom;
    Result.Height := 20;
    Result.HitTest := False;
    Result.StyledSettings := [];
    Result.TextSettings.FontColor := Color;
    Result.TextSettings.Font.Size := Tam;
    if Negrita then
      Result.TextSettings.Font.Style := [TFontStyle.fsBold];
    Result.TextSettings.WordWrap := False;
    Result.TextSettings.Trimming := TTextTrimming.Character;
    Result.Text := T;
  end;

begin
  Foto := F;
  Card := TRectangle.Create(Self);
  Card.Parent := FotosGrid;
  Card.Margins.Rect := TRectF.Create(5, 5, 5, 5);
  Card.Fill.Color := COLOR_CARTA;
  Card.Stroke.Kind := TBrushKind.None;
  Card.XRadius := 12;
  Card.YRadius := 12;
  Card.Padding.Rect := TRectF.Create(6, 6, 6, 6);
  Card.OnClick := Manejar(Card, procedure begin AbrirDetalle(Foto) end);

  // Se crean de abajo hacia arriba porque comparten Align Bottom.
  L2 := Etiqueta(FechaLocal(F.Creada), COLOR_GRIS, 12, False);
  L1 := Etiqueta(IfThen(F.Sesion = '', 'sin sesión', F.Sesion), TAlphaColors.White, 14, True);
  L2.Position.Y := 1E6;  // la fecha queda hasta abajo, la sesion encima
  Par := TLayout.Create(Self);
  Par.Parent := Card;
  Par.Align := TAlignLayout.Client;
  Par.HitTest := False;
  I1 := Imagen(TAlignLayout.Left);
  I2 := Imagen(TAlignLayout.Right);
  if F.Rgb <> '' then
    PonerImagen(I1, UrlArchivo(F.Id, F.Rgb, True), True);
  if F.Ir <> '' then
    PonerImagen(I2, UrlArchivo(F.Id, F.Ir, True), True);
end;

procedure TFormAdmin.AbrirDetalle(const F: TFoto);
var
  C: TVertScrollBox;
  I1, I2: TImage;
  EdS, EdP, EdN: TEdit;
  Id: string;

  function Grande(const Etiq, Archivo: string): TImage;
  begin
    Texto(C, Etiq, COLOR_GRIS, 12).Margins.Top := 10;
    Result := TImage.Create(Self);
    Apilar(Result, C, 4);
    Result.Height := (ClientWidth - 24) * 0.75;
    Result.WrapMode := TImageWrapMode.Fit;
    Result.Tag := NativeInt(C);
    if Archivo <> '' then
      PonerImagen(Result, UrlArchivo(F.Id, Archivo, False), False);
  end;

begin
  Id := F.Id;
  C := NuevaPantalla(TabFotos, IfThen(F.Sesion = '', 'Foto', F.Sesion));
  I1 := Grande('RGB', F.Rgb);
  I2 := Grande('INFRARROJO', F.Ir);
  Seccion(C, 'Datos');
  EdS := Campo(C, 'Sesión', F.Sesion);
  EdP := Campo(C, 'Parcela', F.Parcela);
  EdN := Campo(C, 'Notas', F.Notas);
  Boton(C, 'Guardar cambios',
    procedure
    var
      J: TJSONObject;
    begin
      J := TJSONObject.Create;
      try
        J.AddPair('sesion', EdS.Text);
        J.AddPair('parcela', EdP.Text);
        J.AddPair('notas', EdN.Text);
        OcultarTeclado;
        Accion('PATCH', '/api/collections/capturas/records/' + Id, J.ToJSON, 'Cambios guardados',
          procedure begin CargarFotos(False) end);
      finally
        J.Free;
      end;
    end);
  Fila(C, 'Tomada', FechaLocal(F.Creada)).Margins.Top := 12;
  Fila(C, 'Secuencia', F.Secuencia.ToString);
  Fila(C, 'Dispositivo', F.Dispositivo);
  Fila(C, 'ID', F.Id);
  Seccion(C, 'Compartir');
  Boton(C, 'Compartir o guardar foto RGB', procedure begin Compartir(I1) end);
  Boton(C, 'Compartir o guardar foto infrarroja', procedure begin Compartir(I2) end);
  Seccion(C, 'Borrar');
  Boton(C, 'Borrar de PocketBase',
    procedure
    begin
      Confirmar('¿Borrar este par de fotos de PocketBase? La copia que queda en la Pi (pestaña Almacén) no se borra.',
        procedure
        begin
          Accion('DELETE', '/api/collections/capturas/records/' + Id, '', 'Foto borrada',
            procedure
            begin
              CerrarPantalla(C);
              CargarFotos(False);
            end);
        end);
    end, True);
end;

procedure TFormAdmin.Compartir(Img: TImage);
var
  Hoja: IFMXShareSheetActionsService;
begin
  if Img.Bitmap.IsEmpty then
    Avisar('La foto todavía se está descargando', True)
  else if TPlatformServices.Current.SupportsPlatformService(IFMXShareSheetActionsService, Hoja) then
    Hoja.Share(Img, '', Img.Bitmap)
  else
    Avisar('Compartir solo está disponible en el celular', True);
end;

procedure TFormAdmin.AbrirTomarFoto;
var
  C: TVertScrollBox;
  EdS, EdP, EdN: TEdit;
  SpP, SpC: TSpinBox;
begin
  if FToken = '' then
  begin
    Avisar('Primero conéctate en la pestaña Ajustes', True);
    Exit;
  end;
  C := NuevaPantalla(TabFotos, 'Tomar foto');
  Seccion(C, 'Datos de la toma');
  EdS := Campo(C, 'Sesión (vacío = fecha y hora)', '');
  EdP := Campo(C, 'Parcela', '');
  EdN := Campo(C, 'Notas', '');
  Seccion(C, 'Captura');
  SpP := Numero(C, 'Pares RGB/IR', 1, 50, StrToIntDef(Aj('camara.pares', '1'), 1));
  SpC := Numero(C, 'Segundos entre pares', 0, 3600, Round(StrToFloatDef(Aj('camara.cada', '5'), 5, TFormatSettings.Invariant)), 5);
  Texto(C, 'Cada par es una foto RGB y una infrarroja (mueve el filtro IR-Cut). Se suben a PocketBase y queda copia en la Pi.');
  Boton(C, 'Tomar',
    procedure
    var
      J: TJSONObject;
    begin
      J := TJSONObject.Create;
      try
        J.AddPair('sesion', EdS.Text);
        J.AddPair('parcela', EdP.Text);
        J.AddPair('notas', EdN.Text);
        J.AddPair('pares', TJSONNumber.Create(Round(SpP.Value)));
        J.AddPair('cada', TJSONNumber.Create(Round(SpC.Value)));
        Accion('POST', '/api/ndvicam/capturar', J.ToJSON, 'Tomando fotos, aparecen en unos segundos…',
          procedure begin CerrarPantalla(C) end);
      finally
        J.Free;
      end;
    end);
end;

{ ---------------------------------------------------------------- ventanas del profesor }

procedure TFormAdmin.ConstruirVentanas;
var
  Arriba, Abajo: TLayout;
  Lb: TLabel;
  Bt: TButton;
begin
  // Comando: interruptor arriba, terminal en medio, campo para escribir abajo.
  Arriba := TLayout.Create(Self);
  Arriba.Parent := TabComando;
  Arriba.Align := TAlignLayout.Top;
  Arriba.Height := 48;
  Arriba.Padding.Rect := TRectF.Create(14, 6, 10, 0);
  SwLimpio := TSwitch.Create(Self);
  SwLimpio.Parent := Arriba;
  SwLimpio.Align := TAlignLayout.Right;
  SwLimpio.Width := 78;
  SwLimpio.Margins.Rect := TRectF.Create(0, 6, 0, 6);
  SwLimpio.IsChecked := FLogLimpio;
  SwLimpio.OnSwitch := Manejar(SwLimpio, GuardarIni);
  Lb := TLabel.Create(Self);
  Lb.Parent := Arriba;
  Lb.Align := TAlignLayout.Client;
  Lb.StyledSettings := [];
  Lb.TextSettings.FontColor := TAlphaColors.White;
  Lb.TextSettings.Font.Size := 15;
  Lb.Text := 'Salida idéntica a la Pi';

  Abajo := TLayout.Create(Self);
  Abajo.Parent := TabComando;
  Abajo.Align := TAlignLayout.Bottom;
  Abajo.Height := 58;
  Abajo.Padding.Rect := TRectF.Create(8, 4, 8, 10);
  Bt := TButton.Create(Self);
  Bt.Parent := Abajo;
  Bt.Align := TAlignLayout.Right;
  Bt.Width := 90;
  Bt.Margins.Left := 8;
  Bt.Text := 'Enviar';
  Bt.StyledSettings := Bt.StyledSettings - [TStyledSetting.FontColor];
  Bt.TextSettings.FontColor := COLOR_TEXTO;
  Bt.OnClick := Manejar(Bt, EnviarComando);
  EdComando := TEdit.Create(Self);
  EdComando.Parent := Abajo;
  EdComando.Align := TAlignLayout.Client;
  EdComando.TextPrompt := 'Comando de la Pi (capturar, ayuda…)';
  EdComando.StyledSettings := EdComando.StyledSettings - [TStyledSetting.FontColor];
  EdComando.TextSettings.FontColor := TAlphaColors.White;
  EdComando.ReturnKeyType := TReturnKeyType.Send;
  EdComando.OnKeyDown := ComandoTecla;

  V1 := NuevaVentana(TabComando, 'NDVI-1 · Comando', '');
  V2 := NuevaVentana(TabAlmacen, 'NDVI-2 · Almacenamiento de la Pi', '<< NUEVO PAR');
  V3 := NuevaVentana(TabPB, 'NDVI-3 · PocketBase', '<< NUEVO REGISTRO');

  Abajo := TLayout.Create(Self);
  Abajo.Parent := TabAlmacen;
  Abajo.Align := TAlignLayout.Bottom;
  Abajo.Height := 60;
  Abajo.Padding.Rect := TRectF.Create(8, 4, 8, 10);
  Bt := TButton.Create(Self);
  Bt.Parent := Abajo;
  Bt.Align := TAlignLayout.Client;
  Bt.Text := 'Borrar copias en la Pi…';
  Bt.StyledSettings := Bt.StyledSettings - [TStyledSetting.FontColor];
  Bt.TextSettings.FontColor := COLOR_TEXTO;
  Bt.OnClick := Manejar(Bt, AbrirBorrarCopias);

  Agregar1('CAPTURA NDVICam');
  Agregar1('');
  Agregar1('Escribe un comando de la Pi y presiona Enviar, por ejemplo:');
  Agregar1('   capturar');
  Agregar1('   camara -t now');
  Agregar1('   python3 ndvicam_subir.py --sesion vuelo-1 --pares 3 --cada 5');
  Agregar1('   tail -20 ~/ndvicam_capturas.log');
  Agregar1('(escribe ayuda para ver todos; limpiar borra la ventana)');
  V2.Escribir('Conéctate en Ajustes para ver el almacenamiento de la Pi.');
  V3.Escribir('Conectando con PocketBase…');
end;

procedure TFormAdmin.Tick(Sender: TObject);
begin
  if AvisoRect.Visible and (Now > AvisoHasta) then
    AvisoRect.Visible := False;
  if FServidor = '' then
    Exit;
  RefrescarPocketBase;
  if FToken <> '' then
    RefrescarAlmacen;
  if (FToken <> '') and (Now < FLogHasta) then
    RefrescarLog;
  V2.Aviso.Visible := Now < V2.AvisoHasta;
  V3.Aviso.Visible := Now < V3.AvisoHasta;
end;

procedure TFormAdmin.Agregar1(const S: string);
begin
  FSalida1.Add(S);
  while FSalida1.Count > 300 do
    FSalida1.Delete(0);
  V1.Escribir(FSalida1.Text.TrimRight, True);
end;

procedure TFormAdmin.ComandoTecla(Sender: TObject; var Key: Word; var KeyChar: WideChar; Shift: TShiftState);
begin
  if Key = vkReturn then
  begin
    Key := 0;
    EnviarComando;
  end;
end;

// "Enviar" ejecuta y cierra el teclado (en iOS el teclado no se podia cerrar; aqui tampoco se queda pegado).
procedure TFormAdmin.EnviarComando;
var
  Linea: string;
begin
  Linea := Trim(EdComando.Text);
  EdComando.Text := '';
  OcultarTeclado;
  if Linea <> '' then
    EjecutarComando(Linea);
end;

// Todo lo que no sea "limpiar" se manda a la Pi, que valida el comando contra su lista (ndvicam_comandos.js).
procedure TFormAdmin.EjecutarComando(const Linea: string);
var
  Orden, Cuerpo: string;
  Limpio: Boolean;
  J: TJSONObject;
begin
  Limpio := SwLimpio.IsChecked;
  if Limpio then
    Agregar1(PromptPi + Linea)
  else
  begin
    Agregar1('');
    Agregar1('$ ' + Linea);
  end;
  Orden := LowerCase(Linea);
  if (Orden = 'limpiar') or (Orden = 'clear') then
  begin
    FSalida1.Clear;
    V1.Escribir('');
    Exit;
  end;
  if FToken = '' then
  begin
    Agregar1('Primero conéctate en la pestaña Ajustes.');
    Exit;
  end;
  J := TJSONObject.Create;
  try
    J.AddPair('linea', Linea);
    Cuerpo := J.ToJSON;
  finally
    J.Free;
  end;
  if Orden = 'ayuda' then
    Api('GET', '/api/ndvicam/ayuda', '',
      procedure(Codigo: Integer; Resp: string)
      begin
        MostrarRespuesta(Resp, IfThen(Codigo = 200, '', ErrorDe(Codigo, Resp)), Limpio);
      end)
  else
    Api('POST', '/api/ndvicam/comando', Cuerpo,
      procedure(Codigo: Integer; Resp: string)
      begin
        if (Codigo = 200) or (Codigo = 400) then
          MostrarRespuesta(Resp, '', Limpio)
        else
          MostrarRespuesta(Resp, ErrorDe(Codigo, Resp), Limpio);
      end);
end;

procedure TFormAdmin.MostrarRespuesta(const Resp, Err: string; Limpio: Boolean);
var
  R: TJSONValue;
  Lineas: TJSONArray;
  I: Integer;
  Mensaje: string;
begin
  if Err <> '' then
  begin
    Agregar1('[error] ' + Err);
    Exit;
  end;
  R := TJSONObject.ParseJSONValue(Resp);
  if R = nil then
  begin
    Agregar1('[error] la Pi respondió algo que no es JSON');
    Exit;
  end;
  try
    Mensaje := R.GetValue<string>('error', R.GetValue<string>('message', ''));
    if Mensaje <> '' then
    begin
      Agregar1(Mensaje);
      Exit;
    end;
    Lineas := R.GetValue<TJSONArray>('lineas', nil);
    if Lineas <> nil then
      for I := 0 to Lineas.Count - 1 do
        Agregar1(Lineas.Items[I].Value);
    if R.GetValue<Boolean>('fondo', False) then
    begin
      // Comando largo: su salida se va leyendo del log de la Pi hasta la marca de fin.
      FLogDesde := R.GetValue<Integer>('desde', 0);
      FLogHasta := Now + EncodeTime(0, 3, 0, 0);
      FLogLimpio := Limpio;
      if not Limpio then
        Agregar1('(ejecutándose en la Pi, la salida aparece en vivo…)');
    end;
  finally
    R.Free;
  end;
end;

procedure TFormAdmin.RefrescarLog;
begin
  if FOcupadoLog then
    Exit;
  FOcupadoLog := True;
  Api('GET', '/api/ndvicam/log?desde=' + FLogDesde.ToString, '',
    procedure(Codigo: Integer; Resp: string)
    var
      R: TJSONValue;
      Lineas: TJSONArray;
      I: Integer;
      L: string;
    begin
      FOcupadoLog := False;
      if Codigo <> 200 then
        Exit;
      R := TJSONObject.ParseJSONValue(Resp);
      if R = nil then
        Exit;
      try
        Lineas := R.GetValue<TJSONArray>('lineas', nil);
        if Lineas = nil then
          Exit;
        for I := 0 to Lineas.Count - 1 do
        begin
          L := Lineas.Items[I].Value;
          Inc(FLogDesde);
          if L.StartsWith(MARCA_FIN) then
          begin
            FLogHasta := 0;  // el comando termino
            L := Trim(Copy(L, Length(MARCA_FIN) + 1, MaxInt));
            if not FLogLimpio then
              if L = '0' then
                Agregar1('[terminado]')
              else
                Agregar1('[terminado con código ' + L + ']');
            Break;
          end;
          Agregar1(L);
        end;
      finally
        R.Free;
      end;
    end);
end;

procedure TFormAdmin.RefrescarAlmacen;
begin
  if FOcupado2 then
    Exit;
  FOcupado2 := True;
  Api('GET', '/api/ndvicam/almacen', '',
    procedure(Codigo: Integer; Resp: string)
    begin
      FOcupado2 := False;
      if Codigo = 200 then
        PintarAlmacen(Resp, '')
      else
        PintarAlmacen(Resp, ErrorDe(Codigo, Resp));
    end);
end;

procedure TFormAdmin.PintarAlmacen(const Resp, Err: string);
var
  R, C, A: TJSONValue;
  Carpetas, Archivos: TJSONArray;
  SB: TStringBuilder;
  I, K, Pares: Integer;
begin
  if Err <> '' then
  begin
    V2.Escribir('ALMACENAMIENTO DE LA PI   ' + Hora + sLineBreak + sLineBreak + 'Sin respuesta de la Pi (' + Err + '), reintentando…');
    Exit;
  end;
  R := TJSONObject.ParseJSONValue(Resp);
  if R = nil then
    Exit;  // respuesta que no es JSON (por ejemplo, una pagina de error del tunel)
  SB := TStringBuilder.Create;
  try
    Pares := R.GetValue<Integer>('pares', 0);
    if (FParesPi >= 0) and (Pares > FParesPi) then
      V2.MarcarNuevo;
    FParesPi := Pares;
    SB.AppendLine('ALMACENAMIENTO DE LA PI   ' + Hora);
    SB.AppendLine(R.GetValue<string>('ruta', ''));
    SB.AppendLine;
    SB.AppendLine('Pares guardados: ' + Pares.ToString + '   Espacio: ' + Tam(R.GetValue<Int64>('bytes', 0)));
    SB.AppendLine;
    FCarpetas := nil;
    Carpetas := R.GetValue<TJSONArray>('carpetas', nil);
    if Carpetas <> nil then
      for I := 0 to Carpetas.Count - 1 do
      begin
        C := Carpetas.Items[I];
        FCarpetas := FCarpetas + [C.GetValue<string>('nombre', '')];
        SB.AppendLine('[carpeta] ' + C.GetValue<string>('nombre', ''));
        Archivos := C.GetValue<TJSONArray>('archivos', nil);
        if Archivos <> nil then
          for K := 0 to Archivos.Count - 1 do
          begin
            A := Archivos.Items[K];
            SB.AppendLine('   ' + A.GetValue<string>('nombre', '').PadRight(12) + Tam(A.GetValue<Int64>('bytes', 0)));
          end;
      end;
    SB.AppendLine;
    SB.Append('Tarjeta SD: ' + R.GetValue<string>('disco', '?'));
    V2.Escribir(SB.ToString);
  finally
    SB.Free;
    R.Free;
  end;
end;

procedure TFormAdmin.RefrescarPocketBase;
begin
  if FOcupado3 then
    Exit;
  FOcupado3 := True;
  Api('GET', '/api/collections/capturas/records?sort=-created&perPage=3', '',
    procedure(Codigo: Integer; Resp: string)
    begin
      FOcupado3 := False;
      if Codigo = 200 then
        PintarPocketBase(Resp, '')
      else
        PintarPocketBase(Resp, ErrorDe(Codigo, Resp));
    end);
end;

procedure TFormAdmin.PintarPocketBase(const Resp, Err: string);
var
  R, Item: TJSONValue;
  Items: TJSONArray;
  SB: TStringBuilder;
  I, Total: Integer;
  Id: string;
begin
  if Err <> '' then
  begin
    V3.Escribir('POCKETBASE · colección capturas   ' + Hora + sLineBreak + sLineBreak +
      'Sin respuesta de ' + FServidor + ' (' + Err + '), reintentando…');
    Exit;
  end;
  R := TJSONObject.ParseJSONValue(Resp);
  if R = nil then
    Exit;
  SB := TStringBuilder.Create;
  try
    Total := R.GetValue<Integer>('totalItems', 0);
    if (FTotalPB >= 0) and (Total <> FTotalPB) then
    begin
      if Total > FTotalPB then
        V3.MarcarNuevo;
      CargarFotos(False);  // llego o se borro un registro: la galeria se actualiza sola
    end;
    FTotalPB := Total;
    SB.AppendLine('POCKETBASE · colección capturas   ' + Hora);
    SB.AppendLine('Registros en la base: ' + Total.ToString);
    Items := R.GetValue<TJSONArray>('items', nil);
    if (Items = nil) or (Items.Count = 0) then
      SB.Append(sLineBreak + 'Todavía no hay capturas. Escribe "capturar" en la pestaña Comando.')
    else
      for I := 0 to Items.Count - 1 do
      begin
        Item := Items.Items[I];
        Id := Item.GetValue<string>('id', '');
        SB.AppendLine;
        SB.AppendLine('registro ' + Id + '   ' + Copy(Item.GetValue<string>('created', ''), 1, 19) + ' UTC');
        SB.AppendLine('  sesion: ' + Item.GetValue<string>('sesion', '-') +
          '   secuencia: ' + FormatFloat('0', Item.GetValue<Double>('secuencia', 0)) +
          '   dispositivo: ' + Item.GetValue<string>('dispositivo', '-'));
        SB.AppendLine('  img_rgb: ' + Item.GetValue<string>('img_rgb', '-'));
        SB.AppendLine('  img_ir:  ' + Item.GetValue<string>('img_ir', '-'));
        if I = 0 then
          SB.AppendLine('  archivo en disco: pb_data/storage/' + Item.GetValue<string>('collectionId', '') + '/' + Id + '/');
      end;
    V3.Escribir(SB.ToString.TrimRight);
  finally
    SB.Free;
    R.Free;
  end;
end;

procedure TFormAdmin.AbrirBorrarCopias;
var
  C: TVertScrollBox;
  S: string;
begin
  if FToken = '' then
  begin
    Avisar('Primero conéctate en la pestaña Ajustes', True);
    Exit;
  end;
  C := NuevaPantalla(TabAlmacen, 'Copias en la Pi');
  Texto(C, 'Borra la copia local de un par en ~/Desktop/NDVIPhotos/capturas. El registro de PocketBase no se toca.');
  if Length(FCarpetas) = 0 then
    Texto(C, 'No hay carpetas.', COLOR_GRIS, 14).Margins.Top := 20;
  for S in FCarpetas do
    AgregarCopia(C, S);
end;

procedure TFormAdmin.AgregarCopia(C: TVertScrollBox; const Carpeta: string);
var
  Bt: TButton;
begin
  Bt := nil;
  Bt := Boton(C, 'Borrar ' + Carpeta,
    procedure
    begin
      Confirmar('¿Borrar la copia local ' + Carpeta + ' de la Pi?',
        procedure
        begin
          Accion('DELETE', '/api/ndvicam/almacen/' + Carpeta, '', 'Copia local borrada',
            procedure
            begin
              if FPantallas.Contains(C) then
                Bt.Enabled := False;
            end);
        end);
    end, True);
end;

{ ---------------------------------------------------------------- Ajustes }

procedure TFormAdmin.PedirConstruirAjustes;
begin
  // Diferido: quien lo pide suele ser un boton que se va a destruir al reconstruir la pantalla.
  TThread.ForceQueue(nil, ConstruirAjustes);
end;

procedure TFormAdmin.CargarAjustes(const Despues: TProc);
begin
  if FToken = '' then
    Exit;
  Api('GET', '/api/ndvicam/ajustes', '',
    procedure(Codigo: Integer; Resp: string)
    var
      R: TJSONValue;
    begin
      if Codigo <> 200 then
      begin
        Avisar('Ajustes: ' + ErrorDe(Codigo, Resp), True);
        Exit;
      end;
      R := TJSONObject.ParseJSONValue(Resp);
      if R is TJSONObject then
      begin
        FAjustes.Free;
        FAjustes := TJSONObject(R);
      end
      else
        R.Free;
      if Assigned(Despues) then
        Despues();
    end);
end;

// Pantalla de inicio de sesion: el estilo oscuro de Android dibuja los TEdit y TButton casi transparentes
// sobre el fondo, asi que aqui cada campo va en una tarjeta con borde, titulo blanco arriba y texto blanco.
function CampoClaro(F: TFormAdmin; P: TFmxObject; const Titulo, Valor: string): TEdit;
var
  Lb: TLabel;
  Caja: TRectangle;
begin
  Lb := F.Texto(P, Titulo, TAlphaColors.White, 15);
  Lb.Margins.Top := 12;
  Lb.TextSettings.Font.Style := [TFontStyle.fsBold];
  Caja := TRectangle.Create(F);
  F.Apilar(Caja, P, 6);
  Caja.Height := 52;
  Caja.Fill.Color := COLOR_CARTA;
  Caja.Stroke.Color := COLOR_VERDE;
  Caja.Stroke.Thickness := 1.5;
  Caja.XRadius := 10;
  Caja.YRadius := 10;
  Caja.Padding.Rect := TRectF.Create(12, 4, 12, 4);
  Result := TEdit.Create(F);
  Result.Parent := Caja;
  Result.Align := TAlignLayout.Client;
  Result.Text := Valor;
  Result.StyledSettings := [];
  Result.TextSettings.FontColor := TAlphaColors.White;
  Result.TextSettings.Font.Size := 16;
end;

// Boton principal verde con texto negro en negritas (se lee aunque el brillo este bajo).
function BotonVerde(F: TFormAdmin; P: TFmxObject; const Texto: string; const Clic: TProc): TRectangle;
var
  Lb: TLabel;
begin
  Result := TRectangle.Create(F);
  F.Apilar(Result, P, 18);
  Result.Height := 52;
  Result.Fill.Color := COLOR_VERDE;
  Result.Stroke.Kind := TBrushKind.None;
  Result.XRadius := 12;
  Result.YRadius := 12;
  Result.Cursor := crHandPoint;
  Result.OnClick := F.Manejar(Result, Clic);
  Lb := TLabel.Create(F);
  Lb.Parent := Result;
  Lb.Align := TAlignLayout.Client;
  Lb.HitTest := False;
  Lb.StyledSettings := [];
  Lb.TextSettings.HorzAlign := TTextAlign.Center;
  Lb.TextSettings.FontColor := TAlphaColors.Black;
  Lb.TextSettings.Font.Size := 17;
  Lb.TextSettings.Font.Style := [TFontStyle.fsBold];
  Lb.Text := Texto;
end;

procedure TFormAdmin.ConstruirAjustes;
var
  C: TVertScrollBox;
  EdServ, EdCor, EdCla: TEdit;
  Red: string;
begin
  if Cerrando then
    Exit;
  C := AjustesScroll;
  Limpiar(C);
  if FToken = '' then
  begin
    Texto(C, 'Conectar con la Pi', TAlphaColors.White, 24).TextSettings.Font.Style := [TFontStyle.fsBold];
    EdServ := CampoClaro(Self, C, 'Dirección de la Pi', FServidor);
    EdServ.KeyboardType := TVirtualKeyboardType.URL;
    Texto(C, 'En el hotspot ITTJ es http://172.20.10.14:8090. También sirve el link https de trycloudflare.', COLOR_TEXTO, 13);
    Texto(C, 'Cuenta de superusuario de PocketBase', COLOR_VERDE, 14).Margins.Top := 16;
    EdCor := CampoClaro(Self, C, 'Correo', FCorreo);
    EdCor.KeyboardType := TVirtualKeyboardType.EmailAddress;
    EdCla := CampoClaro(Self, C, 'Contraseña', '');
    EdCla.Password := True;
    BotonVerde(Self, C, 'Conectar', procedure begin Conectar(EdServ.Text, EdCor.Text, EdCla.Text) end);
    Texto(C, 'Estado', TAlphaColors.White, 15).Margins.Top := 20;
    Texto(C, FEstado, COLOR_TEXTO, 15);
    Texto(C, 'Sin sesión solo funciona la pestaña Fotos (las fotos son públicas).', COLOR_TEXTO, 13);
    Exit;
  end;

  Texto(C, 'Ajustes de la Pi', TAlphaColors.White, 24).TextSettings.Font.Style := [TFontStyle.fsBold];
  Boton(C, 'Actualizar', procedure begin CargarAjustes(PedirConstruirAjustes) end);
  Seccion(C, 'Conexión');
  Fila(C, 'Cuenta', FEstado);
  Boton(C, 'Cerrar sesión', procedure begin CerrarSesion('Sesión cerrada') end, True);

  Seccion(C, 'Estado de la Pi');
  if FAjustes = nil then
    Texto(C, 'Leyendo la Pi…', COLOR_TEXTO, 14)
  else
  begin
    Fila(C, 'Nombre', Aj('sistema.nombre'));
    Fila(C, 'IP', Trim(Aj('sistema.ip')));
    Red := Aj('sistema.red');
    if Red <> '' then
      Red := Red + '  (' + Aj('sistema.rssi', '?') + ' dBm)';
    Fila(C, 'Red Wi-Fi', Red);
    Fila(C, 'Temperatura', Aj('sistema.temp'));
    Fila(C, 'Cámara', Aj('sistema.camara'));
    Fila(C, 'Tarjeta SD', Aj('sistema.disco'));
    Fila(C, 'Memoria', Aj('sistema.memoria'));
    Fila(C, 'Encendida', Aj('sistema.encendida'));
    Fila(C, 'Zona horaria', Aj('sistema.zona'));
    Fila(C, 'Hora de la Pi', Aj('sistema.hora'));
  end;

  Seccion(C, 'Configuración');
  Boton(C, 'Cámara y captura  >', AbrirCamara);
  Boton(C, 'Tomas programadas  >', AbrirProgramas);
  Boton(C, 'Red Wi-Fi  >', AbrirWifi);
  Boton(C, 'Hora y nombre  >', AbrirHoraNombre);

  Seccion(C, 'Sistema');
  Boton(C, 'Reiniciar PocketBase',
    procedure begin AccionSistema('reiniciar_pocketbase', '¿Reiniciar PocketBase? La app pierde conexión ~1 minuto.', 'Reiniciando PocketBase') end);
  Boton(C, 'Reiniciar la Pi',
    procedure begin AccionSistema('reiniciar', '¿Reiniciar la Raspberry Pi? Tarda ~1 minuto en volver.', 'Reiniciando la Pi') end);
  Boton(C, 'Apagar la Pi',
    procedure begin AccionSistema('apagar', '¿Apagar la Raspberry Pi? Para prenderla hay que desconectar y conectar la corriente.', 'Apagando la Pi') end, True);
end;

procedure TFormAdmin.AccionSistema(const Clave, Pregunta, Exito: string);
begin
  Confirmar(Pregunta,
    procedure
    var
      J: TJSONObject;
    begin
      J := TJSONObject.Create;
      try
        J.AddPair('accion', Clave);
        Accion('POST', '/api/ndvicam/sistema', J.ToJSON, Exito);
      finally
        J.Free;
      end;
    end);
end;

procedure TFormAdmin.AbrirCamara;
var
  C: TVertScrollBox;
  CbRes, CbRot, CbEsp: TComboBox;
  SpCal, SpPar, SpCada: TSpinBox;
  SwInv: TSwitch;
  I, IdxRes: Integer;
  Espera: Double;
begin
  if FAjustes = nil then
  begin
    Avisar('Todavía no se leen los ajustes de la Pi', True);
    Exit;
  end;
  C := NuevaPantalla(TabAjustes, 'Cámara y captura');
  IdxRes := 1;
  for I := 0 to High(ANCHOS) do
    if ANCHOS[I] = StrToIntDef(Aj('camara.ancho', '1280'), 1280) then
      IdxRes := I;
  Espera := StrToFloatDef(Aj('camara.espera_filtro', '1.5'), 1.5, TFormatSettings.Invariant);

  Seccion(C, 'Foto');
  CbRes := Lista(C, 'Resolución', ['640 × 480', '1280 × 960', '1920 × 1440', '2592 × 1944'], IdxRes);
  SpCal := Numero(C, 'Calidad JPEG', 10, 100, StrToIntDef(Aj('camara.calidad', '90'), 90), 5);
  CbRot := Lista(C, 'Rotación', ['0°', '90°', '180°', '270°'], StrToIntDef(Aj('camara.rotacion', '0'), 0) div 90);
  Seccion(C, 'Captura');
  SpPar := Numero(C, 'Pares por toma', 1, 50, StrToIntDef(Aj('camara.pares', '1'), 1));
  SpCada := Numero(C, 'Segundos entre pares', 0, 3600, Round(StrToFloatDef(Aj('camara.cada', '5'), 5, TFormatSettings.Invariant)));
  CbEsp := Lista(C, 'Espera del filtro', ['0.5 s', '1.0 s', '1.5 s', '2.0 s', '2.5 s', '3.0 s'], Round(Espera * 2) - 1);
  SwInv := Interruptor(C, 'Invertir filtro IR-Cut', Aj('camara.invertir_filtro', 'false') = 'true');
  Texto(C, 'Se usan en capturar, camara -t now, el botón Tomar foto y las tomas programadas. Invertir sirve si el RGB y el IR salen al revés.');
  Boton(C, 'Guardar en la Pi',
    procedure
    var
      J: TJSONObject;
    begin
      J := TJSONObject.Create;
      try
        J.AddPair('ancho', TJSONNumber.Create(ANCHOS[CbRes.ItemIndex]));
        J.AddPair('alto', TJSONNumber.Create(ALTOS[CbRes.ItemIndex]));
        J.AddPair('calidad', TJSONNumber.Create(Round(SpCal.Value)));
        J.AddPair('rotacion', TJSONNumber.Create(CbRot.ItemIndex * 90));
        J.AddPair('pares', TJSONNumber.Create(Round(SpPar.Value)));
        J.AddPair('cada', TJSONNumber.Create(Round(SpCada.Value)));
        J.AddPair('espera_filtro', TJSONNumber.Create((CbEsp.ItemIndex + 1) / 2));
        J.AddPair('invertir_filtro', TJSONBool.Create(SwInv.IsChecked));
        Accion('POST', '/api/ndvicam/ajustes/camara', J.ToJSON, 'Ajustes de cámara guardados',
          procedure begin CargarAjustes(nil) end);
      finally
        J.Free;
      end;
    end);
end;

procedure TFormAdmin.AbrirProgramas;
var
  C: TVertScrollBox;
begin
  C := NuevaPantalla(TabAjustes, 'Tomas programadas');
  Texto(C, 'Cargando…', COLOR_TEXTO, 14);
  CargarProgramas(C);
end;

procedure TFormAdmin.CargarProgramas(C: TVertScrollBox);
begin
  Api('GET', '/api/collections/programas/records?sort=-created&perPage=100', '',
    procedure(Codigo: Integer; Resp: string)
    var
      R: TJSONValue;
      Items: TJSONArray;
      I: Integer;
    begin
      if not FPantallas.Contains(C) then
        Exit;  // la pantalla ya se cerro
      Limpiar(C);
      Boton(C, 'Secuencia de prueba (en segundos)  >', AbrirSecuenciaPrueba);
      Texto(C, 'Para pruebas: toma varias fotos seguidas, sin esperar minutos. Los programas de abajo se repiten cada cierto número de minutos.');
      Boton(C, '+ Nueva toma programada', procedure begin AbrirNuevoPrograma(C) end);
      if Codigo <> 200 then
      begin
        Texto(C, ErrorDe(Codigo, Resp), COLOR_AMARILLO, 14);
        Exit;
      end;
      R := TJSONObject.ParseJSONValue(Resp);
      try
        Items := nil;
        if R <> nil then
          Items := R.GetValue<TJSONArray>('items', nil);
        if (Items = nil) or (Items.Count = 0) then
          Texto(C, 'No hay tomas programadas. Toca "+ Nueva toma programada" para crear una.', COLOR_GRIS, 14).Margins.Top := 16
        else
          for I := 0 to Items.Count - 1 do
            AgregarPrograma(C, Items.Items[I]);
      finally
        R.Free;
      end;
      Texto(C, 'La Pi revisa cada minuto y toma las fotos cuando le toca, aunque la app esté cerrada.').Margins.Top := 14;
    end);
end;

procedure TFormAdmin.AgregarPrograma(C: TVertScrollBox; P: TJSONValue);
var
  Id, Nombre, Detalle, Ultima: string;
  Ts: Double;
  Card: TRectangle;
  Sw: TSwitch;
  Info: TLayout;
  L1, L2: TLabel;
begin
  Id := P.GetValue<string>('id', '');
  Nombre := P.GetValue<string>('nombre', '');
  if Nombre = '' then
    Nombre := P.GetValue<string>('sesion', 'Programa');
  Ts := P.GetValue<Double>('ultima_ts', 0);
  if Ts > 0 then
    Ultima := FormatDateTime('dd/mm hh:nn', UnixToDateTime(Round(Ts), False))
  else
    Ultima := 'nunca';
  Detalle := Format('Cada %d min · %d par(es) · última: %s',
    [Round(P.GetValue<Double>('cada_min', 0)), Round(P.GetValue<Double>('pares', 1)), Ultima]);

  Card := TRectangle.Create(Self);
  Apilar(Card, C, 8);
  Card.Height := 66;
  Card.Fill.Color := COLOR_CARTA;
  Card.Stroke.Kind := TBrushKind.None;
  Card.XRadius := 10;
  Card.YRadius := 10;
  Card.Padding.Rect := TRectF.Create(12, 6, 8, 6);

  Sw := TSwitch.Create(Self);
  Sw.Parent := Card;
  Sw.Align := TAlignLayout.Right;
  Sw.Width := 78;
  Sw.Margins.Rect := TRectF.Create(0, 12, 0, 12);
  Sw.IsChecked := P.GetValue<Boolean>('activo', False);
  Sw.OnSwitch := Manejar(Sw,
    procedure
    var
      J: TJSONObject;
    begin
      J := TJSONObject.Create;
      try
        J.AddPair('activo', TJSONBool.Create(Sw.IsChecked));
        Accion('PATCH', '/api/collections/programas/records/' + Id, J.ToJSON,
          IfThen(Sw.IsChecked, 'Programa activado', 'Programa pausado'));
      finally
        J.Free;
      end;
    end);

  Info := TLayout.Create(Self);
  Info.Parent := Card;
  Info.Align := TAlignLayout.Client;
  L1 := TLabel.Create(Self);
  L1.Parent := Info;
  L1.Align := TAlignLayout.Top;
  L1.Height := 26;
  L1.StyledSettings := [];
  L1.TextSettings.FontColor := COLOR_TEXTO;
  L1.TextSettings.Font.Size := 15;
  L1.Text := Nombre;
  L2 := TLabel.Create(Self);
  L2.Parent := Info;
  L2.Align := TAlignLayout.Client;
  L2.StyledSettings := [];
  L2.TextSettings.FontColor := COLOR_GRIS;
  L2.TextSettings.Font.Size := 12;
  L2.Text := Detalle;

  Boton(C, 'Borrar "' + Nombre + '"',
    procedure
    begin
      Confirmar('¿Borrar el programa "' + Nombre + '"?',
        procedure
        begin
          Accion('DELETE', '/api/collections/programas/records/' + Id, '', 'Programa borrado',
            procedure begin CargarProgramas(C) end);
        end);
    end, True).Margins.Top := 2;
end;

// Una sola tanda de pares cada pocos segundos, para ver en vivo como aparecen en la carpeta de la Pi.
procedure TFormAdmin.AbrirSecuenciaPrueba;
var
  C: TVertScrollBox;
  EdSes: TEdit;
  SpPares, SpCada: TSpinBox;
begin
  C := NuevaPantalla(TabAjustes, 'Secuencia de prueba');
  Seccion(C, 'Secuencia');
  EdSes := Campo(C, 'Sesión', 'prueba-' + FormatDateTime('hhnnss', Now));
  SpPares := Numero(C, 'Pares RGB/IR', 1, 50, 5);
  SpCada := Numero(C, 'Espera entre pares (s)', 0, 60, 5);
  Texto(C, 'Cada par tarda unos 7 s más la espera y crea una carpeta nueva en ~/Desktop/NDVIPhotos/capturas de la Pi.');
  Boton(C, 'Iniciar secuencia',
    procedure
    var
      J: TJSONObject;
    begin
      J := TJSONObject.Create;
      try
        J.AddPair('sesion', Trim(EdSes.Text));
        J.AddPair('notas', 'Secuencia de prueba');
        J.AddPair('pares', TJSONNumber.Create(Round(SpPares.Value)));
        J.AddPair('cada', TJSONNumber.Create(Round(SpCada.Value)));
        OcultarTeclado;
        Accion('POST', '/api/ndvicam/capturar', J.ToJSON, 'Secuencia iniciada en la Pi',
          procedure begin CerrarPantalla(C) end);
      finally
        J.Free;
      end;
    end);
end;

procedure TFormAdmin.AbrirNuevoPrograma(Lista: TVertScrollBox);
var
  C: TVertScrollBox;
  EdNom, EdSes, EdPar: TEdit;
  SpMin, SpPares, SpSeg: TSpinBox;
  SwAct: TSwitch;
begin
  C := NuevaPantalla(TabAjustes, 'Nueva toma programada');
  Seccion(C, 'Programa');
  EdNom := Campo(C, 'Nombre (ej. Monitoreo lote 2)', '');
  EdSes := Campo(C, 'Sesión', '');
  EdPar := Campo(C, 'Parcela', '');
  Seccion(C, 'Frecuencia');
  SpMin := Numero(C, 'Cada cuántos minutos', 1, 1440, 30);
  SpPares := Numero(C, 'Pares por toma', 1, 50, 1);
  SpSeg := Numero(C, 'Segundos entre pares', 0, 3600, 5, 5);
  SwAct := Interruptor(C, 'Activo', True);
  Boton(C, 'Crear',
    procedure
    var
      J: TJSONObject;
    begin
      if (Trim(EdNom.Text) = '') and (Trim(EdSes.Text) = '') then
      begin
        Avisar('Escribe un nombre o una sesión', True);
        Exit;
      end;
      J := TJSONObject.Create;
      try
        J.AddPair('nombre', EdNom.Text);
        J.AddPair('sesion', EdSes.Text);
        J.AddPair('parcela', EdPar.Text);
        J.AddPair('cada_min', TJSONNumber.Create(Round(SpMin.Value)));
        J.AddPair('pares', TJSONNumber.Create(Round(SpPares.Value)));
        J.AddPair('cada_seg', TJSONNumber.Create(Round(SpSeg.Value)));
        J.AddPair('activo', TJSONBool.Create(SwAct.IsChecked));
        J.AddPair('ultima_ts', TJSONNumber.Create(0));
        Accion('POST', '/api/collections/programas/records', J.ToJSON, 'Programa creado',
          procedure
          begin
            CerrarPantalla(C);
            if FPantallas.Contains(Lista) then
              CargarProgramas(Lista);
          end);
      finally
        J.Free;
      end;
    end);
end;

procedure TFormAdmin.AbrirWifi;
var
  C: TVertScrollBox;
begin
  if FAjustes = nil then
  begin
    Avisar('Todavía no se leen los ajustes de la Pi', True);
    Exit;
  end;
  C := NuevaPantalla(TabAjustes, 'Red Wi-Fi');
  FCercanas := nil;
  ConstruirWifi(C);
end;

procedure TFormAdmin.ConstruirWifi(C: TVertScrollBox);
var
  Redes: TJSONArray;
  I, K: Integer;
  R: TJSONValue;
  Guardada: Boolean;
begin
  Limpiar(C);
  Fila(C, 'Conectada a', Aj('sistema.red')).Margins.Top := 10;
  Texto(C, 'Agregar una red no cambia la conexión actual: la Pi la usa cuando no encuentre otra conocida. ' +
    'ITTJ (hotspot del iPhone) está protegida y no se puede borrar.');
  Seccion(C, 'Redes guardadas');
  Redes := FAjustes.GetValue<TJSONArray>('redes', nil);
  if Redes <> nil then
    for I := 0 to Redes.Count - 1 do
    begin
      R := Redes.Items[I];
      AgregarRedGuardada(C, R.GetValue<Integer>('id', -1), R.GetValue<string>('ssid', ''),
        R.GetValue<Boolean>('actual', False), R.GetValue<Boolean>('protegida', False));
    end;
  Seccion(C, 'Redes cercanas');
  Boton(C, 'Buscar redes',
    procedure
    begin
      Avisar('Buscando redes (tarda unos 5 s)…');
      Api('GET', '/api/ndvicam/wifi/escanear', '',
        procedure(Codigo: Integer; Resp: string)
        var
          J, X: TJSONValue;
          Lista: TJSONArray;
          N: TRedCercana;
          A: Integer;
        begin
          if not FPantallas.Contains(C) then
            Exit;
          if Codigo <> 200 then
          begin
            Avisar('Buscar redes: ' + ErrorDe(Codigo, Resp), True);
            Exit;
          end;
          FCercanas := nil;
          J := TJSONObject.ParseJSONValue(Resp);
          try
            Lista := nil;
            if J <> nil then
              Lista := J.GetValue<TJSONArray>('redes', nil);
            if Lista <> nil then
              for A := 0 to Lista.Count - 1 do
              begin
                X := Lista.Items[A];
                N.Ssid := X.GetValue<string>('ssid', '');
                N.Senal := X.GetValue<Integer>('senal', 0);
                N.Segura := X.GetValue<Boolean>('segura', False);
                FCercanas := FCercanas + [N];
              end;
          finally
            J.Free;
          end;
          ConstruirWifi(C);
        end);
    end);
  for I := 0 to High(FCercanas) do
  begin
    Guardada := False;
    if Redes <> nil then
      for K := 0 to Redes.Count - 1 do
        if Redes.Items[K].GetValue<string>('ssid', '') = FCercanas[I].Ssid then
          Guardada := True;
    AgregarRedCercana(C, FCercanas[I], Guardada);
  end;
  Boton(C, 'Agregar red oculta…',
    procedure
    var
      Cb: TInputCloseQueryProc;
    begin
      Cb := procedure(const Res: TModalResult; const Valores: array of string)
        begin
          if (Res = mrOk) and (Trim(Valores[0]) <> '') then
            GuardarRed(C, Trim(Valores[0]), Valores[1]);
        end;
      TDialogService.InputQuery('Red oculta', ['Nombre de la red', #1'Contraseña'], ['', ''], Cb);
    end);
end;

procedure TFormAdmin.AgregarRedGuardada(C: TVertScrollBox; Id: Integer; const Ssid: string; Actual, Protegida: Boolean);
var
  Estado: string;
begin
  if Actual then
    Estado := 'conectada'
  else if Protegida then
    Estado := 'protegida'
  else
    Estado := '';
  if Protegida and Actual then
    Estado := 'conectada · protegida';
  Fila(C, Ssid, Estado);
  if not (Actual or Protegida) then
    Boton(C, 'Borrar ' + Ssid,
      procedure
      begin
        Confirmar('¿Borrar la red ' + Ssid + ' de la Pi?',
          procedure
          begin
            Accion('DELETE', '/api/ndvicam/wifi/' + Id.ToString, '', 'Red ' + Ssid + ' borrada',
              procedure
              begin
                CargarAjustes(
                  procedure
                  begin
                    if FPantallas.Contains(C) then
                      ConstruirWifi(C);
                  end);
              end);
          end);
      end, True).Margins.Top := 2;
end;

procedure TFormAdmin.AgregarRedCercana(C: TVertScrollBox; const R: TRedCercana; Guardada: Boolean);
var
  Bt: TButton;
  Ssid: string;
begin
  Ssid := R.Ssid;
  Bt := Boton(C, Format('%s%s   %d dBm%s', [R.Ssid, IfThen(R.Segura, '  (con clave)', ''), R.Senal,
    IfThen(Guardada, '   · guardada', '')]),
    procedure begin PedirClaveRed(C, Ssid) end);
  Bt.Enabled := not Guardada;
end;

procedure TFormAdmin.PedirClaveRed(C: TVertScrollBox; const Ssid: string);
var
  Cb: TInputCloseQueryProc;
begin
  Cb := procedure(const Res: TModalResult; const Valores: array of string)
    begin
      if Res = mrOk then
        GuardarRed(C, Ssid, Valores[0]);
    end;
  TDialogService.InputQuery('Agregar ' + Ssid, [#1'Contraseña (vacía si es abierta)'], [''], Cb);
end;

procedure TFormAdmin.GuardarRed(C: TVertScrollBox; const Ssid, Clave: string);
var
  J: TJSONObject;
begin
  J := TJSONObject.Create;
  try
    J.AddPair('ssid', Ssid);
    J.AddPair('clave', Clave);
    Accion('POST', '/api/ndvicam/wifi', J.ToJSON, 'Red ' + Ssid + ' guardada en la Pi',
      procedure
      begin
        CargarAjustes(
          procedure
          begin
            if FPantallas.Contains(C) then
              ConstruirWifi(C);
          end);
      end);
  finally
    J.Free;
  end;
end;

procedure TFormAdmin.AbrirHoraNombre;
var
  C: TVertScrollBox;
  CbZona: TComboBox;
  EdNom: TEdit;
  Actual: string;
  Opciones: TArray<string>;
  I, Idx: Integer;
begin
  if FAjustes = nil then
  begin
    Avisar('Todavía no se leen los ajustes de la Pi', True);
    Exit;
  end;
  C := NuevaPantalla(TabAjustes, 'Hora y nombre');
  Actual := Aj('sistema.zona');
  Opciones := [];
  for I := 0 to High(ZONAS) do
    Opciones := Opciones + [ZONAS[I]];
  Idx := -1;
  for I := 0 to High(Opciones) do
    if Opciones[I] = Actual then
      Idx := I;
  if (Idx < 0) and (Actual <> '') then
  begin
    Opciones := [Actual] + Opciones;
    Idx := 0;
  end;
  Seccion(C, 'Hora');
  CbZona := Lista(C, 'Zona horaria', Opciones, Max(Idx, 0));
  Fila(C, 'Hora de la Pi', Aj('sistema.hora'));
  Boton(C, 'Guardar zona horaria',
    procedure
    var
      J: TJSONObject;
    begin
      J := TJSONObject.Create;
      try
        J.AddPair('zona', CbZona.Selected.Text);
        Accion('POST', '/api/ndvicam/ajustes/zona', J.ToJSON, 'Zona horaria cambiada',
          procedure begin CargarAjustes(nil) end);
      finally
        J.Free;
      end;
    end);
  Texto(C, 'Para el centro de México usa America/Mexico_City.');
  Seccion(C, 'Nombre del dispositivo');
  EdNom := Campo(C, 'Nombre', Aj('sistema.nombre'));
  Boton(C, 'Guardar nombre',
    procedure
    var
      J: TJSONObject;
    begin
      J := TJSONObject.Create;
      try
        J.AddPair('nombre', Trim(EdNom.Text));
        OcultarTeclado;
        Accion('POST', '/api/ndvicam/ajustes/nombre', J.ToJSON, 'Nombre cambiado',
          procedure begin CargarAjustes(nil) end);
      finally
        J.Free;
      end;
    end);
  Texto(C, 'Es el "dispositivo" que se guarda en cada captura y el que sale en el prompt pi@nombre. Minúsculas, números y guiones.');
end;

end.
