program NDVICamAdmin;

uses
  System.StartUpCopy,
  FMX.Forms,
  uAdmin in 'uAdmin.pas' {FormAdmin};

{$R *.res}

begin
  Application.Initialize;
  Application.CreateForm(TFormAdmin, FormAdmin);
  Application.Run;
end.
