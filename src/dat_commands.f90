module dat_commands
    use, intrinsic :: iso_fortran_env, only: error_unit
    use dat_elab, only: elab_configured, elab_create, elab_update
    use dat_entry, only: entry_t, entry_parse, entry_to_text, entry_has, &
        entry_text, entry_set, entry_remove, entry_set_field, &
        entry_remove_field, json_quote
    use dat_place, only: place_t, place_open, place_copy_in, place_store_files, &
        place_store_record, place_read_record, place_restore_files, &
        place_list_records, place_finish, write_text
    use fortstd_string, only: string_t
    use fx_cache_fs, only: cache_unlink
    use fx_immutable_manifest, only: immutable_id_valid
    use fx_proc, only: proc_file_read
    implicit none
    private

    character(len=*), parameter :: METADATA = 'metadata.json'
    character(len=*), parameter :: HASH = 'sha256:'

    public :: dat_run

contains

    !! Run one command. code is 0, 1 after an error and 2 for a wrong command.
    subroutine dat_run(args, code)
        type(string_t), intent(in) :: args(:)
        integer, intent(out) :: code
        character(len=:), allocatable :: error

        code = 2
        if (size(args) == 0) then
            call usage()
            return
        end if
        error = ''
        select case (args(1)%s)
        case ('pull')
            if (size(args) == 2) then
                call pull(args(2)%s, error)
                code = 0
            end if
        case ('commit')
            if (size(args) == 3) then
                if (args(2)%s == '-m') then
                    call commit(args(3)%s, error)
                    code = 0
                end if
            end if
        case ('push')
            if (size(args) == 1) then
                call push(error)
                code = 0
            end if
        case ('list')
            if (size(args) == 1) then
                call list(error)
                code = 0
            end if
        end select
        if (code /= 0) then
            call usage()
        else if (len(error) > 0) then
            write (error_unit, '(a)') 'dat: '//error
            code = 1
        end if
    end subroutine dat_run

    subroutine usage()
        write (error_unit, '(a)') 'Usage:', &
            '  dat pull <path>       copy a directory of the storage to here', &
            '  dat pull <run>        restore a stored run as directory <run>', &
            '  dat commit -m <text>  describe the run started here', &
            '  dat push              store this directory as a finished run', &
            '  dat list              list the stored runs'
    end subroutine usage

    subroutine pull(what, error)
        character(len=*), intent(in) :: what
        character(len=:), allocatable, intent(out) :: error
        type(place_t) :: place
        type(entry_t) :: record
        character(len=:), allocatable :: text, files
        logical :: ok

        call place_open(place, error)
        if (len(error) > 0) return
        if (.not. is_run_name(what)) then
            if (.not. is_inside(what)) then
                error = 'not a path inside the storage: '//what
                return
            end if
            call place_copy_in(place, what, '.', error)
            if (len(error) == 0) print '(a)', 'Copied '//what
            return
        end if

        inquire (file=what, exist=ok)
        if (ok) then
            error = what//' already exists here'
            return
        end if
        call place_read_record(place, what, text, error)
        if (len(error) > 0) return
        if (len(text) == 0) then
            error = 'no run '//what//' in '//place%root
            return
        end if
        call entry_parse(text, record, ok)
        files = entry_text(record, 'files')
        if (ok) ok = len(files) == len(HASH) + 64
        if (ok) ok = immutable_id_valid(files(len(HASH) + 1:))
        if (.not. ok) then
            error = 'the record of '//what//' is damaged'
            return
        end if
        call place_restore_files(place, what, files(len(HASH) + 1:), what, error)
        if (len(error) > 0) return
        call place_finish(place, what)
        print '(a)', 'Restored '//what
    end subroutine pull

    !! Describe the run that was started in this directory.
    subroutine commit(message, error)
        character(len=*), intent(in) :: message
        character(len=:), allocatable, intent(out) :: error
        type(entry_t) :: entry
        character(len=:), allocatable :: title, body, before, failure
        integer :: cut
        logical :: ok

        cut = index(message//new_line('a'), new_line('a'))
        title = trim(adjustl(message(:cut - 1)))
        body = strip(message(min(cut, len(message)) + 1:))
        if (len(title) == 0) then
            error = 'the message needs a title'
            return
        end if
        call load(entry, before, error)
        if (len(error) > 0) return
        ! The next run in the same directory gets its own entry.
        if (entry_text(entry, 'status') /= 'running') call start_run(entry, ok)
        call entry_set(entry, 'title', json_quote(title))
        call entry_set_field(entry, 'message', body, ok)
        if (ok) call entry_set_field(entry, 'status', 'running', ok)
        if (ok) call entry_set_field(entry, 'started', now(), ok)
        if (.not. ok) then
            error = METADATA//' has a member metadata that is not from eLabFTW'
            return
        end if
        call save(entry, error)
        if (len(error) > 0) return
        print '(a)', 'Run '//entry_text(entry, 'run')//' is running'
        if (.not. elab_configured()) return

        failure = ''
        if (.not. entry_has(entry, 'id')) then
            call elab_create(entry, failure)
            ! Saved at once, so that a repetition uses the same experiment.
            if (len(failure) == 0) call save(entry, error)
            if (len(error) > 0) return
        end if
        if (len(failure) == 0) call elab_update(entry, failure)
        if (len(failure) > 0) print '(a)', 'Warning: '//failure
    end subroutine commit

    !! Store this directory. The record is written last, and a failure restores
    !! metadata.json, so a run is never reported as finished before it is safe.
    subroutine push(error)
        character(len=:), allocatable, intent(out) :: error
        type(entry_t) :: entry, record
        type(place_t) :: place
        character(len=:), allocatable :: before, run, text, failure
        character(len=64) :: files
        integer :: n_files, cleanup
        logical :: ok, stored

        call place_open(place, error)
        if (len(error) > 0) return
        call load(entry, before, error)
        if (len(error) > 0) return
        ok = .true.
        if (.not. entry_has(entry, 'run')) call start_run(entry, ok)
        if (ok .and. entry_text(entry, 'status') /= 'finished') &
            call finish_run(entry, ok)
        if (.not. ok) then
            error = METADATA//' has a member metadata that is not from eLabFTW'
            return
        end if

        stored = .false.
        do
            run = entry_text(entry, 'run')
            if (.not. is_run_name(run)) then
                error = METADATA//' contains an invalid name of the run'
                exit
            end if
            call save(entry, error)
            if (len(error) > 0) exit
            call place_store_files(place, run, '.', files, n_files, error)
            if (len(error) > 0) exit
            call place_read_record(place, run, text, error)
            if (len(error) > 0) exit
            if (len(text) == 0) then
                record = entry
                call entry_set(record, 'files', json_quote(HASH//files))
                call place_store_record(place, run, entry_to_text(record)// &
                    new_line('a'), error)
                exit
            end if
            call entry_parse(text, record, ok)
            stored = ok .and. entry_text(record, 'files') == HASH//files
            if (stored) exit
            ! The directory changed after the last push: this is another run.
            call place_finish(place, run)
            call start_run(entry, ok)
            if (ok) call finish_run(entry, ok)
        end do
        if (len(error) > 0) then
            if (len(before) > 0) then
                call write_text(METADATA, before, failure)
            else
                call cache_unlink(METADATA, cleanup)
            end if
            return
        end if
        call place_finish(place, run)
        if (stored) then
            print '(a)', 'Already stored as run '//run
            return
        end if
        print '(a,i0,a)', 'Stored run '//run//' with ', n_files, ' files'
        if (.not. (elab_configured() .and. entry_has(entry, 'id'))) return
        call elab_update(entry, failure)
        if (len(failure) > 0) print '(a)', 'Warning: '//failure
    end subroutine push

    subroutine list(error)
        character(len=:), allocatable, intent(out) :: error
        type(place_t) :: place
        type(entry_t) :: record
        character(len=:), allocatable :: names(:), text
        integer :: i, n
        logical :: ok

        call place_open(place, error)
        if (len(error) == 0) call place_list_records(place, names, n, error)
        if (len(error) > 0) return
        do i = 1, n
            call place_read_record(place, trim(names(i)), text, error, &
                fetched=.true.)
            if (len(error) > 0) return
            call entry_parse(text, record, ok)
            if (ok) then
                print '(a)', trim(names(i))//'  '//entry_text(record, 'title')
            else
                print '(a)', trim(names(i))//'  (damaged record)'
            end if
        end do
    end subroutine list

    !! Give the entry a new name and drop what belongs to the previous run.
    subroutine start_run(entry, ok)
        type(entry_t), intent(inout) :: entry
        logical, intent(out) :: ok

        call entry_remove(entry, 'id')
        call entry_remove_field(entry, 'finished', ok)
        if (ok) call entry_set_field(entry, 'run', new_run_name(), ok)
        if (.not. entry_has(entry, 'title')) &
            call entry_set(entry, 'title', json_quote('Untitled'))
    end subroutine start_run

    subroutine finish_run(entry, ok)
        type(entry_t), intent(inout) :: entry
        logical, intent(out) :: ok

        call entry_set_field(entry, 'status', 'finished', ok)
        if (ok) call entry_set_field(entry, 'finished', now(), ok)
    end subroutine finish_run

    subroutine load(entry, text, error)
        type(entry_t), intent(out) :: entry
        character(len=:), allocatable, intent(out) :: text, error
        integer :: n, ierr
        logical :: ok

        error = ''
        text = ''
        inquire (file=METADATA, exist=ok)
        if (ok) then
            call proc_file_read(METADATA, text, n, ierr)
            if (ierr == 0) call entry_parse(text, entry, ok)
            if (ierr /= 0 .or. .not. ok) error = METADATA//' is not a JSON object'
        else
            call entry_parse('{}', entry, ok)
        end if
    end subroutine load

    subroutine save(entry, error)
        type(entry_t), intent(in) :: entry
        character(len=:), allocatable, intent(out) :: error

        call write_text(METADATA, entry_to_text(entry)//new_line('a'), error)
    end subroutine save

    function now() result(text)
        character(len=19) :: text
        character(len=8) :: day
        character(len=10) :: time

        call date_and_time(date=day, time=time)
        text = day(1:4)//'-'//day(5:6)//'-'//day(7:8)//'T'// &
            time(1:2)//':'//time(3:4)//':'//time(5:6)
    end function now

    !! Date, time and six hexadecimal digits, milliseconds and a random number,
    !! for example 20261224-180000-0f9a1c. The names sort by time.
    function new_run_name() result(name)
        character(len=22) :: name
        character(len=8) :: day
        character(len=10) :: time
        integer :: milliseconds
        real :: x

        call random_init(repeatable=.false., image_distinct=.true.)
        call random_number(x)
        call date_and_time(date=day, time=time)
        read (time(8:10), '(i3)') milliseconds
        write (name, '(a,"-",a,"-",2z3.3)') day, time(1:6), milliseconds, &
            int(x*16.0**3)
        name = lower_hex(name)
    end function new_run_name

    pure function lower_hex(text) result(small)
        character(len=*), intent(in) :: text
        character(len=len(text)) :: small
        integer :: i

        small = text
        do i = 1, len(text)
            if (index('ABCDEF', text(i:i)) > 0) &
                small(i:i) = achar(iachar(text(i:i)) + 32)
        end do
    end function lower_hex

    pure logical function is_run_name(text)
        character(len=*), intent(in) :: text

        is_run_name = .false.
        if (len(text) /= 22) return
        is_run_name = verify(text(1:8)//text(10:15), '0123456789') == 0 .and. &
            text(9:9) == '-' .and. text(16:16) == '-' .and. &
            verify(text(17:22), '0123456789abcdef') == 0
    end function is_run_name

    !! A relative path without steps upwards.
    pure logical function is_inside(path)
        character(len=*), intent(in) :: path

        is_inside = .false.
        if (len_trim(path) == 0) return
        if (path(1:1) == '/') return
        if (verify(path, './') == 0) return
        is_inside = index('/'//path//'/', '/../') == 0
    end function is_inside

    pure function strip(text) result(inner)
        character(len=*), intent(in) :: text
        character(len=:), allocatable :: inner
        character(len=*), parameter :: BLANK = ' '//achar(9)//achar(10)//achar(13)
        integer :: first, last

        first = verify(text, BLANK)
        last = verify(text, BLANK, back=.true.)
        inner = ''
        if (first > 0) inner = text(first:last)
    end function strip

end module dat_commands
