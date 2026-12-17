unit uPrincipal;

{ NDVICam Monitor: las mismas 3 ventanas de la Raspberry Pi, pero en Windows/Android/iOS/macOS.
  1 Comando        -> escribes "capturar" + Enter; muestra en vivo lo que imprime el script en la Pi.
  2 Almacenamiento -> carpeta de capturas de la Pi y uso de la SD (GET /api/ndvicam/almacen).
  3 PocketBase     -> ultimos registros de la coleccion capturas (API publica).
  Toda la interfaz se arma en codigo para que el .fmx sea minimo y la app sea multiplataforma. }

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Math,
  System.JSON, System.Threading, System.Net.HttpClient, System.Net.URLClient, System.Generics.Collections,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.StdCtrls, FMX.Edit,
  FMX.Layouts, FMX.Objects, FMX.Controls.Presentation;

type
  // Una "ventana": tarjeta con titulo, aviso de novedad y texto tipo terminal.
  TVentana = class
  public
    Marco: TRectangle;
    Cabecera: TLayout;
    Titulo: TLabel;
    Aviso: TRectangle;
    AvisoTexto: TLabel;
    Scroll: TVertScrollBox;
    Texto: TLabel;
    AvisoHasta: TDateTime;
    procedure Escribir(const S: string; AlFinal: Boolean = False);
    procedure MarcarNuevo;
  end;

  TFormPrincipal = class(TForm)
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormResize(Sender: TObject);
  private
    Barra: TFlowLayout;
    EdServidor, EdCorreo, EdClave, EdComando: TEdit;
    BtConectar: TButton;
    LbEstado: TLabel;
    Contenido: TVertScrollBox;
    V1, V2, V3: TVentana;
    Reloj: TTimer;
    FServidor, FToken: string;
    FOcupado2, FOcupado3, FOcupadoLog: Boolean;
    FTotalPB, FParesPi, FLogDesde: Integer;
    FLogHasta: TDateTime;
    FSalida1: TStringList;
    ChkLimpio: TCheckBox;
    FLogLimpio: Boolean;
    function NuevaVentana(const ATitulo, AAviso: string): TVentana;
    procedure Acomodar;
    procedure ContenidoResize(Sender: TObject);
    procedure Conectar(Sender: TObject);
    procedure Tick(Sender: TObject);
    procedure ComandoTecla(Sender: TObject; var Key: Word; var KeyChar: WideChar; Shift: TShiftState);
    procedure EjecutarComando(const Linea: string);
    procedure Agregar1(const S: string);
    procedure RefrescarAlmacen;
    procedure RefrescarPocketBase;
    procedure RefrescarLog;
    procedure MostrarRespuesta(const Resp, Err: string; Limpio: Boolean);
    procedure PintarAlmacen(const Resp, Err: string);
    procedure PintarPocketBase(const Resp, Err: string);
  end;

var
  FormPrincipal: TFormPrincipal;

implementation

{$R *.fmx}

const
  COLOR_FONDO   = $FF0B1410;
  COLOR_CARTA   = $FF12201A;
  COLOR_BORDE   = $FF2D4A3C;
  COLOR_TERM    = $FF050906;
  COLOR_TEXTO   = $FFDCFCE7;
  COLOR_SALIDA  = $FFB9F6C6;
  COLOR_AMARILLO = $FFEAB308;
  SERVIDOR_POR_DEFECTO = 'http://172.20.10.14:8090';
  PROMPT_PI = 'pi@admin:~/Desktop/NDVIPhotos $ ';   // como se ve en la terminal de la Pi
  MARCA_FIN = '__NDVICAM_FIN__';                    // la Pi la escribe al terminar un comando largo
{$IF Defined(MSWINDOWS)}
  FUENTE_MONO = 'Consolas';
{$ELSEIF Defined(MACOS)}
  FUENTE_MONO = 'Menlo';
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
  try
    Cli.ConnectionTimeout := 4000;
    Cli.ResponseTimeout := 15000;
    Cab := [TNameValuePair.Create('Content-Type', 'application/json')];
    if Token <> '' then
      Cab := Cab + [TNameValuePair.Create('Authorization', Token)];
    if Metodo = 'POST' then
    begin
      Datos := TStringStream.Create(Cuerpo, TEncoding.UTF8);
      try
        Resp := Cli.Post(Url, Datos, nil, Cab);
      finally
        Datos.Free;
      end;
    end
    else
      Resp := Cli.Get(Url, nil, Cab);
    Codigo := Resp.StatusCode;
    Result := Resp.ContentAsString(TEncoding.UTF8);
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

{ ---------------------------------------------------------------- TVentana }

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

{ ---------------------------------------------------------------- formulario }

function TFormPrincipal.NuevaVentana(const ATitulo, AAviso: string): TVentana;
var
  Cab: TLayout;
  Term: TRectangle;
begin
  Result := TVentana.Create;
  Result.Marco := TRectangle.Create(Self);
  Result.Marco.Parent := Contenido;
  Result.Marco.Fill.Color := COLOR_CARTA;
  Result.Marco.Stroke.Color := COLOR_BORDE;
  Result.Marco.XRadius := 10;
  Result.Marco.YRadius := 10;
  Result.Marco.Padding.Rect := TRectF.Create(10, 6, 10, 10);

  Cab := TLayout.Create(Self);
  Cab.Parent := Result.Marco;
  Cab.Align := TAlignLayout.Top;
  Cab.Height := 30;
  Result.Cabecera := Cab;

  Result.Aviso := TRectangle.Create(Self);
  Result.Aviso.Parent := Cab;
  Result.Aviso.Align := TAlignLayout.Right;
  Result.Aviso.Width := 150;
  Result.Aviso.Margins.Rect := TRectF.Create(0, 4, 0, 4);
  Result.Aviso.Fill.Color := COLOR_AMARILLO;
  Result.Aviso.Stroke.Kind := TBrushKind.None;
  Result.Aviso.XRadius := 9;
  Result.Aviso.YRadius := 9;
  Result.Aviso.Visible := False;

  Result.AvisoTexto := TLabel.Create(Self);
  Result.AvisoTexto.Parent := Result.Aviso;
  Result.AvisoTexto.Align := TAlignLayout.Client;
  Result.AvisoTexto.StyledSettings := [];
  Result.AvisoTexto.TextSettings.HorzAlign := TTextAlign.Center;
  Result.AvisoTexto.TextSettings.FontColor := TAlphaColors.Black;
  Result.AvisoTexto.TextSettings.Font.Style := [TFontStyle.fsBold];
  Result.AvisoTexto.TextSettings.Font.Size := 12;
  Result.AvisoTexto.Text := AAviso;

  Result.Titulo := TLabel.Create(Self);
  Result.Titulo.Parent := Cab;
  Result.Titulo.Align := TAlignLayout.Client;
  Result.Titulo.StyledSettings := [];
  Result.Titulo.TextSettings.FontColor := COLOR_TEXTO;
  Result.Titulo.TextSettings.Font.Style := [TFontStyle.fsBold];
  Result.Titulo.TextSettings.Font.Size := 15;
  Result.Titulo.Text := ATitulo;

  Term := TRectangle.Create(Self);
  Term.Parent := Result.Marco;
  Term.Align := TAlignLayout.Client;
  Term.Fill.Color := COLOR_TERM;
  Term.Stroke.Kind := TBrushKind.None;
  Term.XRadius := 6;
  Term.YRadius := 6;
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
  Result.Texto.TextSettings.Font.Size := 13;
  Result.Texto.TextSettings.FontColor := COLOR_SALIDA;
  Result.Texto.TextSettings.VertAlign := TTextAlign.Leading;
end;

procedure TFormPrincipal.FormCreate(Sender: TObject);

  function Campo(const Prompt: string; Ancho: Single): TEdit;
  begin
    Result := TEdit.Create(Self);
    Result.Parent := Barra;
    Result.Width := Ancho;
    Result.Height := 34;
    Result.TextPrompt := Prompt;
    Result.Margins.Rect := TRectF.Create(0, 0, 8, 6);
  end;

begin
  Fill.Kind := TBrushKind.Solid;
  Fill.Color := COLOR_FONDO;
  FSalida1 := TStringList.Create;
  FTotalPB := -1;
  FParesPi := -1;

  // Barra superior: servidor y cuenta de superusuario de PocketBase.
  Barra := TFlowLayout.Create(Self);
  Barra.Parent := Self;
  Barra.Align := TAlignLayout.Top;
  Barra.Height := 52;
  Barra.Padding.Rect := TRectF.Create(10, 10, 10, 4);

  EdServidor := Campo('Servidor (http://IP:8090)', 230);
  EdServidor.Text := SERVIDOR_POR_DEFECTO;
  EdCorreo := Campo('Correo de superusuario', 230);
  EdClave := Campo('Contraseña', 170);
  EdClave.Password := True;

  BtConectar := TButton.Create(Self);
  BtConectar.Parent := Barra;
  BtConectar.Width := 110;
  BtConectar.Height := 34;
  BtConectar.Margins.Rect := TRectF.Create(0, 0, 12, 6);
  BtConectar.Text := 'Conectar';
  BtConectar.OnClick := Conectar;

  LbEstado := TLabel.Create(Self);
  LbEstado.Parent := Barra;
  LbEstado.Width := 330;
  LbEstado.Height := 34;
  LbEstado.StyledSettings := [];
  LbEstado.TextSettings.FontColor := COLOR_TEXTO;
  LbEstado.Text := 'Sin conectar. Escribe tu correo y contraseña de PocketBase.';

  Contenido := TVertScrollBox.Create(Self);
  Contenido.Parent := Self;
  Contenido.Align := TAlignLayout.Client;
  Contenido.OnResize := ContenidoResize;

  V1 := NuevaVentana('NDVI-1 · Comando', '');
  V2 := NuevaVentana('NDVI-2 · Almacenamiento de la Pi', '<< NUEVO PAR');
  V3 := NuevaVentana('NDVI-3 · PocketBase', '<< NUEVO REGISTRO');

  EdComando := TEdit.Create(Self);
  EdComando.Parent := V1.Marco;
  EdComando.Align := TAlignLayout.Bottom;
  EdComando.Height := 36;
  EdComando.Margins.Rect := TRectF.Create(0, 8, 0, 0);
  EdComando.TextPrompt := 'Escribe un comando de la Pi (capturar, ayuda...) y presiona Enter';
  EdComando.ReturnKeyType := TReturnKeyType.Send;
  EdComando.OnKeyDown := ComandoTecla;

  ChkLimpio := TCheckBox.Create(Self);
  ChkLimpio.Parent := V1.Cabecera;
  ChkLimpio.Align := TAlignLayout.Right;
  ChkLimpio.Width := 210;
  ChkLimpio.Text := 'Salida idéntica a la Pi';
  ChkLimpio.StyledSettings := ChkLimpio.StyledSettings - [TStyledSetting.FontColor];
  ChkLimpio.TextSettings.FontColor := COLOR_TEXTO;

  Agregar1('CAPTURA NDVICam');
  Agregar1('');
  Agregar1('Escribe un comando de la Pi y presiona Enter, por ejemplo:');
  Agregar1('   capturar');
  Agregar1('   python3 ndvicam_subir.py --sesion vuelo-1 --pares 3 --cada 5');
  Agregar1('   tail -20 ~/ndvicam_capturas.log');
  Agregar1('(escribe ayuda para ver todos; limpiar borra esta ventana)');
  V2.Escribir('Conéctate arriba para ver el almacenamiento de la Pi.');
  V3.Escribir('Conectando con PocketBase...');

  FServidor := SERVIDOR_POR_DEFECTO;
  Reloj := TTimer.Create(Self);
  Reloj.Interval := 1000;
  Reloj.OnTimer := Tick;
  Reloj.Enabled := True;
  Acomodar;
end;

procedure TFormPrincipal.FormDestroy(Sender: TObject);
begin
  Cerrando := True;
  Reloj.Enabled := False;
  V1.Free;
  V2.Free;
  V3.Free;
  FSalida1.Free;
end;

procedure TFormPrincipal.FormResize(Sender: TObject);
begin
  // En pantallas angostas (celular) la barra ocupa varias filas.
  if ClientWidth >= 1100 then
    Barra.Height := 52
  else if ClientWidth >= 600 then
    Barra.Height := 96
  else
    Barra.Height := 210;
  Acomodar;
end;

procedure TFormPrincipal.ContenidoResize(Sender: TObject);
begin
  Acomodar;
end;

// Escritorio: dos ventanas arriba y PocketBase abajo (como en la Pi). Celular: una debajo de otra.
procedure TFormPrincipal.Acomodar;
var
  W, H, Alto1: Single;
begin
  if (V1 = nil) or (Contenido = nil) then
    Exit;
  W := Contenido.Width - 16;
  H := Contenido.Height - 16;
  if (Contenido.Width >= 800) and (H >= 420) then
  begin
    Alto1 := Round(H * 0.55);
    V1.Marco.SetBounds(8, 8, W / 2 - 4, Alto1);
    V2.Marco.SetBounds(8 + W / 2 + 4, 8, W / 2 - 4, Alto1);
    V3.Marco.SetBounds(8, 16 + Alto1, W, H - Alto1 - 8);
  end
  else
  begin
    V1.Marco.SetBounds(8, 8, W, 340);
    V2.Marco.SetBounds(8, 356, W, 300);
    V3.Marco.SetBounds(8, 664, W, 360);
  end;
end;

{ ---------------------------------------------------------------- conexion }

procedure TFormPrincipal.Conectar(Sender: TObject);
var
  Url, Cuerpo: string;
  J: TJSONObject;
begin
  FServidor := Trim(EdServidor.Text);
  while FServidor.EndsWith('/') do
    FServidor := FServidor.Remove(FServidor.Length - 1);
  FToken := '';
  FTotalPB := -1;
  FParesPi := -1;
  if (Trim(EdCorreo.Text) = '') or (EdClave.Text = '') then
  begin
    LbEstado.Text := 'Solo lectura: sin cuenta solo se ve la ventana 3.';
    Exit;
  end;
  J := TJSONObject.Create;
  try
    J.AddPair('identity', Trim(EdCorreo.Text));
    J.AddPair('password', EdClave.Text);
    Cuerpo := J.ToJSON;
  finally
    J.Free;
  end;
  Url := FServidor + '/api/collections/_superusers/auth-with-password';
  BtConectar.Enabled := False;
  LbEstado.Text := 'Conectando...';
  TTask.Run(
    procedure
    var
      Codigo: Integer;
      Resp, Token, Err: string;
      R: TJSONValue;
    begin
      Token := '';
      Err := '';
      try
        Resp := Pedir('POST', Url, '', Cuerpo, Codigo);
        if Codigo = 200 then
        begin
          R := TJSONObject.ParseJSONValue(Resp);
          if R <> nil then
          try
            Token := R.GetValue<string>('token', '');
          finally
            R.Free;
          end;
        end
        else
          Err := 'correo o contraseña incorrectos (HTTP ' + Codigo.ToString + ')';
      except
        on E: Exception do
          Err := E.Message;
      end;
      TThread.Queue(nil,
        procedure
        begin
          if Cerrando then
            Exit;
          BtConectar.Enabled := True;
          FToken := Token;
          if Token <> '' then
          begin
            EdClave.Text := '';
            LbEstado.Text := 'Conectado a ' + FServidor;
          end
          else
            LbEstado.Text := 'No se pudo entrar: ' + Err;
        end);
    end);
end;

procedure TFormPrincipal.Tick(Sender: TObject);
begin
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

{ ---------------------------------------------------------------- ventana 1: comando }

procedure TFormPrincipal.Agregar1(const S: string);
begin
  FSalida1.Add(S);
  while FSalida1.Count > 300 do
    FSalida1.Delete(0);
  V1.Escribir(FSalida1.Text.TrimRight, True);
end;

procedure TFormPrincipal.ComandoTecla(Sender: TObject; var Key: Word; var KeyChar: WideChar; Shift: TShiftState);
var
  Linea: string;
begin
  if Key = vkReturn then
  begin
    Key := 0;
    Linea := Trim(EdComando.Text);
    EdComando.Text := '';
    if Linea <> '' then
      EjecutarComando(Linea);
  end;
end;

// Todo lo que no sea "limpiar" se manda a la Pi, que valida el comando contra su lista (ndvicam_comandos.js).
procedure TFormPrincipal.EjecutarComando(const Linea: string);
var
  Orden, Servidor, Token, Cuerpo: string;
  Limpio: Boolean;
  J: TJSONObject;
begin
  Limpio := ChkLimpio.IsChecked;
  if Limpio then
    Agregar1(PROMPT_PI + Linea)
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
    Agregar1('Primero conéctate arriba con tu cuenta de PocketBase.');
    Exit;
  end;
  J := TJSONObject.Create;
  try
    J.AddPair('linea', Linea);
    Cuerpo := J.ToJSON;
  finally
    J.Free;
  end;
  Servidor := FServidor;
  Token := FToken;
  TTask.Run(
    procedure
    var
      Codigo: Integer;
      Resp, Err: string;
    begin
      Err := '';
      try
        if Orden = 'ayuda' then
          Resp := Pedir('GET', Servidor + '/api/ndvicam/ayuda', Token, '', Codigo)
        else
          Resp := Pedir('POST', Servidor + '/api/ndvicam/comando', Token, Cuerpo, Codigo);
        if (Codigo <> 200) and (Codigo <> 400) then
          Err := 'la Pi respondió HTTP ' + Codigo.ToString;
      except
        on E: Exception do
          Err := E.Message;
      end;
      TThread.Queue(nil,
        procedure
        begin
          if not Cerrando then
            MostrarRespuesta(Resp, Err, Limpio);
        end);
    end);
end;

procedure TFormPrincipal.MostrarRespuesta(const Resp, Err: string; Limpio: Boolean);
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
        Agregar1('(ejecutándose en la Pi, la salida aparece en vivo...)');
    end;
  finally
    R.Free;
  end;
end;

procedure TFormPrincipal.RefrescarLog;
var
  Url, Token: string;
begin
  if FOcupadoLog then
    Exit;
  FOcupadoLog := True;
  Url := FServidor + '/api/ndvicam/log?desde=' + FLogDesde.ToString;
  Token := FToken;
  TTask.Run(
    procedure
    var
      Codigo: Integer;
      Resp: string;
    begin
      try
        Resp := Pedir('GET', Url, Token, '', Codigo);
        if Codigo <> 200 then
          Resp := '';
      except
        Resp := '';
      end;
      TThread.Queue(nil,
        procedure
        var
          R: TJSONValue;
          Lineas: TJSONArray;
          I: Integer;
          L: string;
        begin
          FOcupadoLog := False;
          if Cerrando or (Resp = '') then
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
    end);
end;

{ ---------------------------------------------------------------- ventana 2: almacenamiento }

procedure TFormPrincipal.RefrescarAlmacen;
var
  Url, Token: string;
begin
  if FOcupado2 then
    Exit;
  FOcupado2 := True;
  Url := FServidor + '/api/ndvicam/almacen';
  Token := FToken;
  TTask.Run(
    procedure
    var
      Codigo: Integer;
      Resp, Err: string;
    begin
      Err := '';
      try
        Resp := Pedir('GET', Url, Token, '', Codigo);
        if Codigo <> 200 then
          Err := 'HTTP ' + Codigo.ToString;
      except
        on E: Exception do
          Err := E.Message;
      end;
      TThread.Queue(nil,
        procedure
        begin
          FOcupado2 := False;
          if not Cerrando then
            PintarAlmacen(Resp, Err);
        end);
    end);
end;

procedure TFormPrincipal.PintarAlmacen(const Resp, Err: string);
var
  R: TJSONValue;
  Carpetas, Archivos: TJSONArray;
  SB: TStringBuilder;
  I, K, Pares: Integer;
  C, A: TJSONValue;
begin
  if Err <> '' then
  begin
    V2.Escribir('ALMACENAMIENTO DE LA PI   ' + Hora + sLineBreak + sLineBreak + 'Sin respuesta de la Pi (' + Err + '), reintentando...');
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
    Carpetas := R.GetValue<TJSONArray>('carpetas', nil);
    if Carpetas <> nil then
      for I := 0 to Carpetas.Count - 1 do
      begin
        C := Carpetas.Items[I];
        SB.AppendLine('[carpeta] ' + C.GetValue<string>('nombre', ''));
        Archivos := C.GetValue<TJSONArray>('archivos', nil);
        if Archivos <> nil then
          for K := 0 to Archivos.Count - 1 do
          begin
            A := Archivos.Items[K];
            SB.AppendLine('   ' + A.GetValue<string>('nombre', '').PadRight(12) + Tam(A.GetValue<Int64>('bytes', 0)).PadLeft(8));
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

{ ---------------------------------------------------------------- ventana 3: PocketBase }

procedure TFormPrincipal.RefrescarPocketBase;
var
  Url: string;
begin
  if FOcupado3 then
    Exit;
  FOcupado3 := True;
  Url := FServidor + '/api/collections/capturas/records?sort=-created&perPage=3';
  TTask.Run(
    procedure
    var
      Codigo: Integer;
      Resp, Err: string;
    begin
      Err := '';
      try
        Resp := Pedir('GET', Url, '', '', Codigo);
        if Codigo <> 200 then
          Err := 'HTTP ' + Codigo.ToString;
      except
        on E: Exception do
          Err := E.Message;
      end;
      TThread.Queue(nil,
        procedure
        begin
          FOcupado3 := False;
          if not Cerrando then
            PintarPocketBase(Resp, Err);
        end);
    end);
end;

procedure TFormPrincipal.PintarPocketBase(const Resp, Err: string);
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
      'Sin respuesta de ' + FServidor + ' (' + Err + '), reintentando...');
    Exit;
  end;
  R := TJSONObject.ParseJSONValue(Resp);
  if R = nil then
    Exit;  // respuesta que no es JSON (por ejemplo, una pagina de error del tunel)
  SB := TStringBuilder.Create;
  try
    Total := R.GetValue<Integer>('totalItems', 0);
    if (FTotalPB >= 0) and (Total > FTotalPB) then
      V3.MarcarNuevo;
    FTotalPB := Total;
    SB.AppendLine('POCKETBASE · colección capturas   ' + Hora);
    SB.AppendLine('Registros en la base: ' + Total.ToString);
    Items := R.GetValue<TJSONArray>('items', nil);
    if (Items = nil) or (Items.Count = 0) then
      SB.Append(sLineBreak + 'Todavía no hay capturas. Escribe "capturar" en la ventana 1.')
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

end.
