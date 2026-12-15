package MIDI::Util;

# ABSTRACT: MIDI and music utilities

our $VERSION = '0.1313';

use strict;
use warnings;

use Carp qw(croak);
use File::Slurper qw(write_text);
use List::Util qw(first);
use MIDI ();
use MIDI::Score ();
use MIDI::Simple ();
use Music::Tempo qw(bpm_to_ms);
use Music::Scales qw(%original_modes);
use Exporter 'import';

use constant TICKS => 96; # nb: used when a score is not given

our @EXPORT = ();
our @EXPORT_OK = qw(
    midi_dump
    reverse_dump
    midi_format
    set_chan_patch
    set_time_signature
    setup_score
    dura_size
    ticks
    timidity_conf
    play_timidity
    play_fluidsynth
    get_microseconds
    score2events
    scale_names
    remove_notes
    TICKS
);

my %DUMPS = (
    volume              => sub { +{ %MIDI::Simple::Volume } },
    length              => sub { +{ %MIDI::Simple::Length } },
    ticks               => sub { +{ map { $_ => $MIDI::Simple::Length{$_} * TICKS } keys %MIDI::Simple::Length } },
    note                => sub { +{ %MIDI::Simple::Note } },
    note2number         => sub { +{ %MIDI::note2number } },
    number2note         => sub { +{ %MIDI::number2note } },
    patch2number        => sub { +{ %MIDI::patch2number } },
    number2patch        => sub { +{ %MIDI::number2patch } },
    notenum2percussion  => sub { +{ %MIDI::notenum2percussion } },
    percussion2notenum  => sub { +{ %MIDI::percussion2notenum } },
    all_events          => sub { [ @MIDI::Event::All_events ] },
    midi_events         => sub { [ @MIDI::Event::MIDI_events ] },
    meta_events         => sub { [ @MIDI::Event::Meta_events ] },
    text_events         => sub { [ @MIDI::Event::Text_events ] },
    nontext_meta_events => sub { [ @MIDI::Event::Nontext_meta_events ] },
);

my %SPELLING = (
    'C##' => [ 'D',  0 ],
    'D##' => [ 'E',  0 ],
    'E##' => [ 'F#', 0 ],
    'F##' => [ 'G',  0 ],
    'G##' => [ 'A',  0 ],
    'A##' => [ 'B',  0 ],
    'B##' => [ 'C#', 1 ],
    'Cbb' => [ 'Bb', -1 ],
    'Dbb' => [ 'C',  0 ],
    'Ebb' => [ 'D',  0 ],
    'Fbb' => [ 'Eb', 0 ],
    'Gbb' => [ 'F',  0 ],
    'Abb' => [ 'G',  0 ],
    'Bbb' => [ 'A',  0 ],
    'E#'  => [ 'F',  0 ],
    'B#'  => [ 'C',  1 ],
    'Cb'  => [ 'B',  -1 ],
    'Fb'  => [ 'E',  0 ],
);

=head1 SYNOPSIS

  use MIDI::Util qw(
    midi_dump
    reverse_dump
    midi_format
    set_chan_patch
    set_time_signature
    setup_score
    dura_size
    ticks
    timidity_conf
    play_timidity
    play_fluidsynth
    get_microseconds
    score2events
    scale_names
    remove_notes
  );

  my $dump = midi_dump('length'); # volume, etc.
  $dump = reverse_dump('length');
  print Dumper $dump;

  my $size = dura_size('dqn'); # 1.5

  my $score = setup_score( bpm => 120, volume => 100 );

  my $ticks = ticks($score);
  my $half = 'd' . ( $size / 2 * $ticks );

  set_time_signature( $score, '5/4' );

  set_chan_patch( $score, 0, 1 );

  my @notes = midi_format('C','C#','Db','D'); # C, Cs, Df, D

  $score->n( $half, @notes );      # MIDI::Simple functionality
  $score->write_score('some.mid'); # "

  my $cfg = timidity_conf('/some/soundfont.sf2');
  timidity_conf('soundfont.sf2', 'timidity.cfg'); # save to a file

  # Or you can just play the score:
  play_timidity($score, 'some.mid');

  my $ms = get_microseconds($score);

  my $events = score2events($score);

  my $names = scale_names();

  my $new_notes = remove_notes([1,2], [qw(Gs5 C5 Ds5)]);
  # [Gs5]

=head1 DESCRIPTION

C<MIDI::Util> comprises handy MIDI and music utilities.

Nothing is exported by default.

=head1 FUNCTIONS

=head2 setup_score

  $score = setup_score;  # Use defaults
  $score = setup_score(  # Override defaults
    lead_in   => $beats,
    volume    => $volume,
    bpm       => $bpm,
    channel   => $channel,
    patch     => $patch,
    octave    => $octave,
    signature => $signature,
  );

Set basic MIDI parameters and return a L<MIDI::Simple> object.  If
given a B<lead_in>, play a hi-hat for that many beats.  Do not
include a B<lead_in> by passing C<0> as its value.

Unknown parameter names, or an odd number of arguments, cause an
exception.

Named parameters and defaults:

  lead_in:   4
  volume:    120
  bpm:       100
  channel:   0
  patch:     0
  octave:    4
  signature: 4/4

=cut

sub setup_score {
    my (@args) = @_;

    croak 'Odd number of arguments' if @args % 2;

    my %defaults = (
        lead_in   => 4,
        volume    => 120,
        bpm       => 100,
        channel   => 0,
        patch     => 0,
        octave    => 4,
        signature => '4/4',
    );

    my %given = @args;

    my @unknown = sort grep { !exists $defaults{$_} } keys %given;
    croak 'Unknown arguments: ' . join ', ', @unknown if @unknown;

    my %args = ( %defaults, %given );

    my $score = MIDI::Simple->new_score();

    set_time_signature($score, $args{signature});

    $score->set_tempo( bpm_to_ms($args{bpm}) * 1000 );

    $score->Channel(9);
    $score->n( 'qn', 42 ) for 1 .. $args{lead_in};

    $score->Volume($args{volume});
    $score->Channel($args{channel});
    $score->Octave($args{octave});
    $score->patch_change( $args{channel}, $args{patch} );

    return $score;
}

=head2 set_chan_patch

  set_chan_patch( $score, $channel );  # Just set the channel
  set_chan_patch( $score, $channel, $patch );

Set the MIDI channel and patch.

Positional parameters and defaults:

  score:   undef (required)
  channel: 0
  patch:   undef

=cut

sub set_chan_patch {
    my ( $score, $channel, $patch ) = @_;

    $channel //= 0;

    $score->patch_change( $channel, $patch )
        if defined $patch;

    $score->noop( 'c' . $channel );
}

=head2 midi_dump

  $dump = midi_dump($name);

Return a hash or array reference of the following L<MIDI>,
L<MIDI::Simple>, and L<MIDI::Event> internal lists. The names are not
case sensitive. A copy is returned, so changing it does not alter the
internal lists. An unknown name returns an empty array reference.

  Hashes:
    volume
    length
    ticks
    note
    note2number
    number2note
    patch2number
    number2patch
    notenum2percussion
    percussion2notenum
  Arrays:
    all_events
    midi_events
    meta_events
    text_events
    nontext_meta_events

=cut

sub midi_dump {
    my ($key) = @_;

    $key //= '';

    my $dump = $DUMPS{ lc $key }
        or return [];

    return $dump->();
}

=head2 reverse_dump

  $by_value = reverse_dump($name);
  $by_value = reverse_dump($name, $precision);

Return the reversed hashref of B<midi_dump()>. The B<precision> only
applies to the C<length> dump. If the dump is not a hash (an unknown
name or one of the event lists), an empty hash reference is returned.

=cut

sub reverse_dump {
    my ($name, $precision) = @_;

    $name      //= '';
    $precision //= -1;

    my $dump = midi_dump($name);
    return {} if ref $dump ne 'HASH';

    my $round = ( lc $name eq 'length' ) && $precision >= 0;

    my %by_value;

    for my $key (sort keys %$dump) {
        my $val = $round
            ? sprintf('%.*f', $precision, $dump->{$key})
            : $dump->{$key};
        $by_value{$val} = $key;
    }

    return \%by_value;
}

=head2 midi_format

  @formatted = midi_format(@notes);
  @formatted = midi_format($bool, @notes);

Change accidentals and double-accidentals into their note
equivalents, e.g. C<Cb> to C<B>, C<C##> to C<D>, etc. If a note has an
octave number, it is adjusted when the note crosses an octave boundary
(e.g. C<B#4> to C<C5> and C<Cb4> to C<B3>). Anything that is not a
note name is passed through unchanged.

If the B<bool> flag is set to C<1> (the default), change sharp C<#>
and flat C<b>, in the list of named notes, to the L<MIDI::Simple>
C<s> and C<f> respectively.

=cut

sub midi_format {
    my (@notes) = @_;

    my $flag = 1;
    if ( @notes && $notes[0] =~ /^[01]$/ ) {
        $flag = shift @notes;
    }

    my @formatted;

    for my $note (@notes) {
        my ($letter, $accidental, $octave) = $note =~ /^([A-G])(##|bb|#|b)?(-?\d+)?$/
            or do { push @formatted, $note; next };

        my $spelled = $letter . ( $accidental // '' );
        my ($name, $shift) = $SPELLING{$spelled}
            ? @{ $SPELLING{$spelled} }
            : ( $spelled, 0 );

        $octave += $shift if defined $octave;

        if ($flag) {
            $name =~ s/#/s/;
            $name =~ s/b/f/;
        }

        push @formatted, $name . ( $octave // '' );
    }

    return @formatted;
}

=head2 set_time_signature

  set_time_signature( $score, $signature );

Set the B<score> C<time_signature> based on the given string, like
C<4/4>, C<6/8>, or C<7/16>. The denominator must be a power of two.
An invalid signature causes an exception.

=cut

sub set_time_signature {
    my ($score, $signature) = @_;

    my ($beats, $divisions) = $signature =~ m{^([1-9]\d*)/([1-9]\d*)$}
        or croak "Invalid time signature: $signature";

    croak "Invalid time signature: $signature"
        if $divisions & ( $divisions - 1 );

    my $power = length( sprintf '%b', $divisions ) - 1;

    $score->time_signature(
        $beats,
        $power,
        ( $divisions >= 8 ? 24 : 18 ),
        8
    );
}

=head2 dura_size

  $size = dura_size($duration);
  $size = dura_size($duration, $ppqn);

Return the B<duration> size based on the L<MIDI::Simple> C<Length>
value (e.g. C<hn>, C<ten>) or number of ticks (if given as C<d###>).
Ticks are not rounded, so C<d48> is C<0.5>.

If a B<ppqn> value is not given, we use the MIDI::Simple value of
C<96> ticks.

=cut

sub dura_size {
    my ($duration, $ppqn) = @_;
    $ppqn ||= TICKS;
    return $1 / $ppqn if $duration =~ /^d(\d+)$/;
    return $MIDI::Simple::Length{$duration};
}

=head2 ticks

  $ticks = ticks($score);

Return the B<score> ticks.

=cut

sub ticks {
    my ($score) = @_;
    return ${ $score->{Tempo} };
}

=head2 timidity_conf

  $timidity_conf = timidity_conf($soundfont);
  timidity_conf($soundfont, $config_file);

A suggested timidity.cfg paragraph to allow you to use the given
soundfont in timidity. If a B<config_file> is given, the timidity
configuration is written to that file.

=cut

sub timidity_conf {
    my ($soundfont, $config_file) = @_;
    my $config = "soundfont $soundfont\n";
    write_text($config_file, $config) if $config_file;
    return $config;
}

sub _run {
    my (@cmd) = @_;
    system(@cmd) == 0
        and return;
    my $reason = $? == -1 ? $! : 'exit status ' . ( $? >> 8 );
    croak "system(@cmd) failed: $reason";
}

=head2 play_timidity

  play_timidity($score_obj, $midi_file, $soundfont, $config_file);

Play a given B<score> named B<midi_file> with C<timidity> and a
B<soundfont> file.

If a soundfont is given, then if a B<config_file> is given, that is
used for the timidity configuration. If not, C<timidity-midi-util.cfg>
is used. If a soundfont is not given, a timidity configuration file is
not rendered and used.

An exception is thrown if C<timidity> cannot be run or fails.

=cut

sub play_timidity {
    my ($score, $midi, $soundfont, $config) = @_;

    $score->write_score($midi);

    my @cmd = ('timidity');

    if ($soundfont) {
        $config ||= 'timidity-midi-util.cfg';
        timidity_conf($soundfont, $config);
        push @cmd, '-c', $config;
    }

    push @cmd, '-Od', $midi;

    _run(@cmd);
}

=head2 play_fluidsynth

  play_fluidsynth($score_obj, $midi_file, $soundfont, \@config);

Play a given B<score> named B<midi_file> with C<fluidsynth> and a
B<soundfont> file and optional system B<config>.

For C<darwin> it is C<-a coreaudio -m coremidi -i>. For linux systems,
this is C<-a alsa -m alsa_seq -i>. For C<MSWin32> there are no
additional options.

If a soundfont is not given, none is passed to C<fluidsynth>.

Of course you'll need to have C<fluidsynth> installed.

An exception is thrown if C<fluidsynth> cannot be run or fails.

=cut

sub play_fluidsynth {
    my ($score, $midi, $soundfont, $config) = @_;

    $score->write_score($midi);

    $config //= $^O eq 'darwin'  ? [qw(-a coreaudio -m coremidi -i)]
              : $^O eq 'MSWin32' ? []
              :                    [qw(-a alsa -m alsa_seq -i)];

    my @cmd = ('fluidsynth', @$config);
    push @cmd, $soundfont if defined $soundfont;
    push @cmd, $midi;

    _run(@cmd);
}

=head2 get_microseconds

  get_microseconds($score_obj);

Calculate the microseconds of a tick given a B<score>, with tempo and
ticks. An exception is thrown if the score has no tempo event.

=cut

sub get_microseconds {
    my ($score) = @_;
    my $tempo = first { $_->[0] eq 'set_tempo' } @{ $score->{Score} };
    croak 'The score has no set_tempo event' unless $tempo;
    return $tempo->[2] / ticks($score);
}

=head2 score2events

  score2events($score_obj);

Return the B<score> as array reference of events.

=cut

sub score2events {
    my ($score) = @_;
    return MIDI::Score::score_r_to_events_r($score->{Score});
}

=head2 scale_names

  $names = scale_names();

Return the scale names as known to the L<Music::Scales> module.

=cut

sub scale_names {
    return [ sort keys %original_modes ];
}

=head2 remove_notes

  $new_notes = remove_notes(\@indices, \@notes);

Remove the given indices from the given chord or list of notes and
return a new array reference. Indices that do not exist are ignored.

=cut

sub remove_notes {
    my ($indices, $notes) = @_;
    my %skip = map { $_ => 1 } @$indices;
    return [ map { $notes->[$_] } grep { !$skip{$_} } 0 .. $#$notes ];
}

1;
__END__

=head1 SEE ALSO

The F<t/01-functions.t> test file and F<eg/*> examples in this distribution.

L<Exporter>

L<File::Slurper>

L<List::Util>

L<MIDI>

L<MIDI::Simple>

L<Music::Tempo>

=cut