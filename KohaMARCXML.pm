package EPrints::Plugin::Import::KohaMARCXML;

use strict;
use EPrints::Plugin::Import;
our @ISA = qw/ EPrints::Plugin::Import /;

sub new {
    my( $class, %params ) = @_;
    my $self = $class->SUPER::new( %params );
    $self->{name} = "Importador MARCXML Koha FADU (Full Mapping)";
    $self->{visible} = "all";
    $self->{produce} = [ 'list/eprint', 'eprint' ];
    $self->{accept} = [ 'data/obj', 'text/xml' ];
    return $self;
}

sub input_fh {
    my( $self, %opts ) = @_;
    my $dataset = $opts{dataset};
    my $filename = $opts{filename};
    my $session = $self->{session};
    
    my $doc = EPrints::XML::parse_xml( $filename, $session );
    unless( defined $doc ) {
        $session->get_repository->log( "KohaMARCXML: Error leyendo el XML." );
        return EPrints::List->new( dataset => $dataset, session => $session, ids => [] );
    }

    my @ids;
    my @records = $doc->getElementsByTagName( "record" );
    
    foreach my $rec ( @records ) {
        my @datafields = $rec->getElementsByTagName( "datafield" );
        next unless scalar(@datafields) > 0;

        my $epdata = $self->xml_to_epdata( $rec );
        
        if( defined $epdata && defined $epdata->{title} && $epdata->{title} ne "" ) {
            my $koha_id = $epdata->{id_number};
            my $existing_eprint;

	    # EL PERRO GUARDIÁN: Control de duplicados en TODO EPrints (buffer + archive)
            if ( defined $koha_id && $koha_id ne "" ) {
                my $ds_eprint = $session->dataset( "eprint" ); # Súper-dataset global
                my $search = EPrints::Search->new(
                    session => $session,
                    dataset => $ds_eprint,
                );
                $search->add_field( $ds_eprint->get_field( "id_number" ), $koha_id, "EX" );
                my $list = $search->perform_search;

                
                if ( $list->count > 0 ) {
                    $existing_eprint = $list->item( 0 );
                }
            }

            if ( defined $existing_eprint ) {
                # Ya existía, actualizamos los metadatos
                $existing_eprint->update( $epdata );
                push @ids, $existing_eprint->get_id;
            } else {
                # Registro nuevo de raíz
                my $dataobj = $self->epdata_to_dataobj( $dataset, $epdata );
                if( defined $dataobj ) {
                    push @ids, $dataobj->get_id;
                }
            }
        }
    }
    
    EPrints::XML::dispose( $doc );
    return EPrints::List->new( dataset => $dataset, session => $session, ids => \@ids );
}

sub xml_to_epdata {
    my( $self, $xml ) = @_;
    my $epdata = {};
    
    $epdata->{type} = "thesis"; 

    my $titulo_245;
    my $titulo_246;
    my @filiaciones;
    my @temporal_data;

    my @datafields = $xml->getElementsByTagName( "datafield" );
    foreach my $df (@datafields) {
        my $tag = $df->getAttribute( "tag" );
        
        # --- 245 Título Principal ($a : $b) ---
        if( $tag eq "245" ) {
            my ($titulo, $subtitulo);
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                my $code = $sf->getAttribute( "code" );
                my $val = EPrints::XML::to_string( $sf );
                $val =~ s/<[^>]+>//g;
                $val =~ s/^\s+|\s+$//g;
                $val =~ s/\s*[:\/;]\s*$//;
                
                $titulo = $val if $code eq "a";
                $subtitulo = $val if $code eq "b";
            }
            if ($titulo) {
                $titulo_245 = $titulo;
                $titulo_245 .= ": $subtitulo" if $subtitulo;
            }
        }
        # --- 246 Título Alternativo / Variante ($a : $b) ---
        elsif( $tag eq "246" ) {
            my ($titulo, $subtitulo);
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                my $code = $sf->getAttribute( "code" );
                my $val = EPrints::XML::to_string( $sf );
                $val =~ s/<[^>]+>//g;
                $val =~ s/^\s+|\s+$//g;
                $val =~ s/\s*[:\/;]\s*$//;
                
                $titulo = $val if $code eq "a";
                $subtitulo = $val if $code eq "b";
            }
            if ($titulo) {
                $titulo_246 = $titulo;
                $titulo_246 .= ": $subtitulo" if $subtitulo;
            }
        }
        # --- 100 Autor Personal Principal ---
        elsif( $tag eq "100" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                if( $sf->getAttribute( "code" ) eq "a" ) {
                    my $val = EPrints::XML::to_string( $sf );
                    $val =~ s/<[^>]+>//g;
                    $val =~ s/^\s+|\s+$//g;
                    if ($val) {
                        my ($family, $given) = split(/,\s*/, $val, 2);
                        push @{ $epdata->{creators} }, { name => { family => $family, given => $given } };
                    }
                }
            }
        }
        # --- 110 Autor Corporativo ---
        elsif( $tag eq "110" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                if( $sf->getAttribute( "code" ) eq "a" ) {
                    my $val = EPrints::XML::to_string( $sf );
                    $val =~ s/<[^>]+>//g;
                    $val =~ s/^\s+|\s+$//g;
                    if ($val) {
                        push @{ $epdata->{corp_creators} }, $val;
                    }
                }
            }
        }
        # --- 700 Contribuidores / Autores Personales Secundarios ---
        elsif( $tag eq "700" ) {
            my ($nombre, $rol_koha);
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                my $code = $sf->getAttribute( "code" );
                my $val = EPrints::XML::to_string( $sf );
                $val =~ s/<[^>]+>//g;
                $val =~ s/^\s+|\s+$//g;
                $nombre = $val if $code eq "a";
                $rol_koha = $val if $code eq "4";
            }

            if ($nombre) {
                my ($family, $given) = split(/,\s*/, $nombre, 2);
                my $r = lc($rol_koha // "");
                $r =~ s/\s+//g; 

                # Si el rol mapea con un asesor de tesis local, va directo a contributors
                if ($r eq 'dir.' || $r eq 'codir.' || $r eq 'jurado' || $r eq 'consejero' || $r eq 'consultor' || $r eq 'drt' || $r eq 'edt') {
                    my $rol_final = 'http://www.loc.gov/loc.terms/relators/OTH';
                    if    ($r eq 'com') { $rol_final = 'http://www.loc.gov/loc.terms/relators/COM'; }
                    elsif ($r eq 'trl') { $rol_final = 'http://www.loc.gov/loc.terms/relators/TRL'; }
                    elsif ($r eq 'ill') { $rol_final = 'http://www.loc.gov/loc.terms/relators/ILL'; }
                    elsif ($r eq 'pht') { $rol_final = 'http://www.loc.gov/loc.terms/relators/PHT'; }
                    elsif ($r eq 'edt') { $rol_final = 'http://www.loc.gov/loc.terms/relators/EDT'; }
                    elsif ($r eq 'pro') { $rol_final = 'http://www.loc.gov/loc.terms/relators/PRO'; }
                    elsif ($r eq 'drt') { $rol_final = 'http://www.loc.gov/loc.terms/relators/DRT'; }
                    elsif ($r eq 'dir.')     { $rol_final = 'dir.'; }
                    elsif ($r eq 'codir.')   { $rol_final = 'codir.'; }
                    elsif ($r eq 'jurado')   { $rol_final = 'jurado'; }
                    elsif ($r eq 'consejero'){ $rol_final = 'consejero'; }
                    elsif ($r eq 'consultor'){ $rol_final = 'consultor'; }

                    push @{ $epdata->{contributors} }, { 
                        name => { family => $family, given => $given }, 
                        type => $rol_final 
                    };
                } else {
                    # Si no es un asesor, actúa como co-autor (creators)
                    push @{ $epdata->{creators} }, { name => { family => $family, given => $given } };
                }
            }
        }
        # --- 710 Contribuidores / Autores Corporativos Secundarios ---
        elsif( $tag eq "710" ) {
            my ($nombre, $rol_koha);
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                my $code = $sf->getAttribute( "code" );
                my $val = EPrints::XML::to_string( $sf );
                $val =~ s/<[^>]+>//g;
                $val =~ s/^\s+|\s+$//g;
                $nombre = $val if $code eq "a";
                $rol_koha = $val if $code eq "4";
            }
            if ($nombre) {
                my $r = lc($rol_koha // "");
                $r =~ s/\s+//g;
                if ($r eq 'dir.' || $r eq 'codir.' || $r eq 'jurado' || $r eq 'consejero' || $r eq 'consultor' || $r eq 'drt' || $r eq 'edt') {
                    my $rol_final = 'http://www.loc.gov/loc.terms/relators/OTH';
                    if    ($r eq 'edt') { $rol_final = 'http://www.loc.gov/loc.terms/relators/EDT'; }
                    elsif ($r eq 'dir.')     { $rol_final = 'dir.'; }
                    elsif ($r eq 'codir.')   { $rol_final = 'codir.'; }
                    push @{ $epdata->{contributors} }, { 
                        name => { family => $nombre, given => "" }, 
                        type => $rol_final 
                    };
                } else {
                    push @{ $epdata->{corp_creators} }, $nombre;
                }
            }
        }
        # --- 373 Filiación del Autor ---
        elsif( $tag eq "373" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                if( $sf->getAttribute( "code" ) eq "a" ) {
                    my $val = EPrints::XML::to_string( $sf );
                    $val =~ s/<[^>]+>//g;
                    $val =~ s/^\s+|\s+$//g;
                    push @filiaciones, "Fil: $val" if $val;
                }
            }
        }
        # --- 502 Institución y Tipo de Tesis ---
        elsif( $tag eq "502" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                my $code = $sf->getAttribute( "code" );
                my $val = EPrints::XML::to_string( $sf );
                $val =~ s/<[^>]+>//g;
                $val =~ s/^\s+|\s+$//g;
                
                if( $code eq "b" ) {
                    my $tipo_koha = lc($val);
                    if ( $tipo_koha =~ /doctorado/ ) { $epdata->{thesis_type} = 'doctorado'; }
                    elsif ( $tipo_koha =~ /maestr/ ) { $epdata->{thesis_type} = 'maestria'; }
                    elsif ( $tipo_koha =~ /posgrado/ ) { $epdata->{thesis_type} = 'posgrado'; }
                    elsif ( $tipo_koha =~ /especializaci/ ) { $epdata->{thesis_type} = 'especializacion'; }
                    else { $epdata->{thesis_type} = 'otro'; }
                }
                elsif( $code eq "c" ) {
                    $epdata->{institution} = $val;
                    push @filiaciones, "Fil: $val" if $val;
                }
            }
        }
        # --- 264 / 260 Editorial y Fecha de Publicación ---
        elsif( $tag eq "264" || $tag eq "260" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                my $code = $sf->getAttribute( "code" );
                my $val = EPrints::XML::to_string( $sf );
                $val =~ s/<[^>]+>//g;
                $val =~ s/^\s+|\s+$//g;
                
                if( $code eq "b" ) {
                    $epdata->{publisher} = $val if $val;
                }
                elsif( $code eq "c" ) {
                    my $year = $val;
                    $year =~ s/\D//g;
                    $epdata->{date} = $year if $year && !$epdata->{date};
                }
            }
        }
        # --- 300 Descripción Física (Páginas) ---
        elsif( $tag eq "300" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                if( $sf->getAttribute( "code" ) eq "a" ) {
                    my $val = EPrints::XML::to_string( $sf );
                    $val =~ s/<[^>]+>//g;
                    $val =~ s/\D//g; 
                    $epdata->{pages} = $val if $val;
                }
            }
        }
        # --- 505 Contenido / Resumen (1ra Instancia -> abstract) ---
        elsif( $tag eq "505" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            my $txt = "";
            foreach my $sf (@subfields) {
                if( $sf->getAttribute( "code" ) eq "s" || $sf->getAttribute( "code" ) eq "a" ) {
                    my $val = EPrints::XML::to_string( $sf );
                    $val =~ s/<[^>]+>//g;
                    $txt .= " " . $val;
                }
            }
            $txt =~ s/^\s+|\s+$//g;
            if ($txt) {
                if (!$epdata->{abstract}) {
                    $epdata->{abstract} = $txt;
                } else {
                    $epdata->{note} .= ($epdata->{note} ? "\n" : "") . $txt;
                }
            }
        }
        # --- 500 / 504 Notas Generales ---
        elsif( $tag eq "500" || $tag eq "504" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                if( $sf->getAttribute( "code" ) eq "a" ) {
                    my $val = EPrints::XML::to_string( $sf );
                    $val =~ s/<[^>]+>//g;
                    $epdata->{note} .= ($epdata->{note} ? "\n" : "") . $val if $val;
                }
            }
        }
        # --- 506 Fecha de Embargo ---
        elsif( $tag eq "506" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                if( $sf->getAttribute( "code" ) eq "c" ) {
                    my $val = EPrints::XML::to_string( $sf );
                    $val =~ s/<[^>]+>//g;
                    $val =~ s/^\s+|\s+$//g;
                    $epdata->{date_embargo} = $val if $val;
                }
            }
        }
        # --- 020 ISBN ---
        elsif( $tag eq "020" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                if( $sf->getAttribute( "code" ) eq "a" ) {
                    my $val = EPrints::XML::to_string( $sf );
                    $val =~ s/<[^>]+>//g;
                    $val =~ s/^\s+|\s+$//g;
                    $epdata->{isbn} = $val if $val;
                }
            }
        }
        # --- 022 / 0202 ISSN ---
        elsif( $tag eq "022" || $tag eq "0202" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                if( $sf->getAttribute( "code" ) eq "a" ) {
                    my $val = EPrints::XML::to_string( $sf );
                    $val =~ s/<[^>]+>//g;
                    $val =~ s/^\s+|\s+$//g;
                    $epdata->{issn} = $val if $val;
                }
            }
        }
        # --- 650 Materias (Carreras de la FADU y Palabras Clave) ---
        elsif( $tag eq "650" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                if( $sf->getAttribute( "code" ) eq "a" ) {
                    my $val = EPrints::XML::to_string( $sf );
                    $val =~ s/<[^>]+>//g;
                    
                    my $materia_limpia = uc($val);
                    $materia_limpia =~ s/^\s+|\s+$//g;

                    my $es_carrera = 0;

                    if ( $materia_limpia eq 'ARQUITECTURA' ) { push @{ $epdata->{subjects} }, 'arquitectura'; $es_carrera = 1; }
                    elsif ( $materia_limpia eq 'DISEÑO GRAFICO' || $materia_limpia eq 'DISEÑO GRÁFICO' ) { push @{ $epdata->{subjects} }, 'dg'; $es_carrera = 1; }
                    elsif ( $materia_limpia eq 'DISEÑO INDUSTRIAL' ) { push @{ $epdata->{subjects} }, 'di'; $es_carrera = 1; }
                    elsif ( $materia_limpia eq 'DISEÑO DE INDUMENTARIA' ) { push @{ $epdata->{subjects} }, 'din'; $es_carrera = 1; }
                    elsif ( $materia_limpia eq 'DISEÑO TEXTIL' ) { push @{ $epdata->{subjects} }, 'dtx'; $es_carrera = 1; }
                    elsif ( $materia_limpia eq 'DISEÑO DE IMAGEN Y SONIDO' ) { push @{ $epdata->{subjects} }, 'dis'; $es_carrera = 1; }
                    elsif ( $materia_limpia eq 'PLANIFICACION Y DISEÑO DEL PAISAJE' || $materia_limpia eq 'PLANIFICACIÓN Y DISEÑO DEL PAISAJE' ) { push @{ $epdata->{subjects} }, 'lpp'; $es_carrera = 1; }
                    elsif ( $materia_limpia eq 'URBANISMO' ) { push @{ $epdata->{subjects} }, 'urb'; $es_carrera = 1; }
                    elsif ( $materia_limpia eq 'DISEÑO' ) { push @{ $epdata->{subjects} }, 'dig'; $es_carrera = 1; }
                    
                    if ( !$es_carrera ) {
                        $epdata->{keywords} .= ($epdata->{keywords} ? ", " : "") . $val;
                    }
                }
            }
        }
        # --- 653 Palabras Clave Libres ---
        elsif( $tag eq "653" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                if( $sf->getAttribute( "code" ) eq "a" ) {
                    my $val = EPrints::XML::to_string( $sf );
                    $val =~ s/<[^>]+>//g;
                    $epdata->{keywords} .= ($epdata->{keywords} ? ", " : "") . $val if $val;
                }
            }
        }
        # --- 041 Idioma (Mapeo a ISO 2 letras para la UI) ---
        elsif( $tag eq "041" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                if( $sf->getAttribute( "code" ) eq "a" ) {
                    my $val = EPrints::XML::to_string( $sf );
                    $val =~ s/<[^>]+>//g;
                    
                    if ($val eq 'spa') { $epdata->{language} = 'es'; }
                    elsif ($val eq 'eng') { $epdata->{language} = 'en'; }
                    elsif ($val eq 'por') { $epdata->{language} = 'pt'; }
                    else { $epdata->{language} = $val; }
                }
            }
        }
        # --- 856 URL Oficial ---
        elsif( $tag eq "856" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                if( $sf->getAttribute( "code" ) eq "u" ) {
                    my $val = EPrints::XML::to_string( $sf );
                    $val =~ s/<[^>]+>//g;
                    $epdata->{official_url} = $val;
                }
            }
        }

        # --- 522 / 651 / 043 / 044 / 513 / 033 / 33 Cobertura y Dimensión Temporal ---
        if ( $tag eq "522" || $tag eq "651" || $tag eq "043" || $tag eq "044" || $tag eq "513" || $tag eq "033" || $tag eq "33" ) {
            my @subfields = $df->getElementsByTagName( "subfield" );
            foreach my $sf (@subfields) {
                my $code = $sf->getAttribute( "code" );
                if ($code eq "a" || $code eq "c" || $code eq "b") {
                    my $val = EPrints::XML::to_string( $sf );
                    $val =~ s/<[^>]+>//g;
                    $val =~ s/^\s+|\s+$//g;
                    push @temporal_data, $val if $val;
                }
            }
            # Mantenemos 651 en keywords por retrocompatibilidad del motor de búsqueda
            if ($tag eq "651") {
                foreach my $sf (@subfields) {
                    if ($sf->getAttribute( "code" ) eq "a") {
                        my $val = EPrints::XML::to_string( $sf );
                        $val =~ s/<[^>]+>//g;
                        $epdata->{keywords} .= ($epdata->{keywords} ? ", " : "") . $val if $val;
                    }
                }
            }
        }
    }

    # --- CONSOLIDACIÓN FINAL DE DATOS ---
    $epdata->{title} = $titulo_245 || $titulo_246;
    
    if (scalar @filiaciones > 0) {
        my %seen;
        my @unique_filiaciones = grep { !$seen{$_}++ } @filiaciones;
        $epdata->{snrd_filiacion} = \@unique_filiaciones;
    } else {
        $epdata->{snrd_filiacion} = ["Universidad. Facultad; Argentina"];
    }

    if (scalar @temporal_data > 0) {
        my %seen;
        my @unique_temp = grep { !$seen{$_}++ } @temporal_data;
        $epdata->{dimension_temporal} = join("; ", @unique_temp);
    }

    # Extraemos el ID único de Koha para el control de duplicados
    my @controlfields = $xml->getElementsByTagName( "controlfield" );
    foreach my $cf (@controlfields) {
        if ( $cf->getAttribute( "tag" ) eq "001" ) {
            my $val = EPrints::XML::to_string( $cf );
            $val =~ s/<[^>]+>//g;
            $epdata->{id_number} = $val; 
        }
    }

    return $epdata;
}

1;
