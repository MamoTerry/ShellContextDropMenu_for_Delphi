object Form1: TForm1
  Left = 0
  Top = 0
  Caption = 'Form1'
  ClientHeight = 441
  ClientWidth = 624
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  OnShow = FormShow
  TextHeight = 15
  object Label1: TLabel
    Left = 12
    Top = 10
    Width = 79
    Height = 15
    Caption = #12459#12524#12531#12488#12501#12457#12523#12480':'
  end
  object ListView1: TListView
    Left = 32
    Top = 64
    Width = 545
    Height = 265
    Columns = <>
    TabOrder = 0
    OnCustomDrawItem = ListView1CustomDrawItem
  end
  object Edit1: TEdit
    Left = 101
    Top = 7
    Width = 377
    Height = 23
    TabOrder = 1
    Text = 'Edit1'
  end
  object Button1: TButton
    Left = 488
    Top = 6
    Width = 89
    Height = 25
    Caption = #12501#12457#12523#12480#12408#31227#21205
    Default = True
    TabOrder = 2
    OnClick = Button1Click
  end
end
