module dat_place
    !! The long-term storage: a directory, or an rclone remote. Both have the
    !! same layout, .dat/store for the files and .dat/runs for the run records.
    use dat_system, only: make_read_only
    use dat_tree, only: tree_store, tree_restore
    use fx_cache_fs, only: cache_ensure_dir, cache_unlink
    use fx_immutable_manifest, only: immutable_manifest_parse
    use fx_immutable_store, only: immutable_store_t, immutable_store_init, &
        immutable_store_put_blob, immutable_store_materialize_blob, &
        immutable_tree_entry_t, IMMUTABLE_OK, IMMUTABLE_TREE, &
        IMMUTABLE_MATERIALIZE_COPY
    use fx_proc, only: proc_exec, proc_result_t, proc_file_read, proc_file_write, &
        proc_path_is_dir, proc_scan_files, proc_tmpfile
    implicit none
    private

    integer, parameter :: ARG_LEN = 4096
    integer, parameter :: HASH_LEN = 64
    integer, parameter :: MODE_FILE = int(o'644')
    !! Exit code of rclone for a source directory that does not exist.
    integer, parameter :: NO_DIRECTORY = 3
    character(len=*), parameter :: STORE = '/.dat/store'
    character(len=*), parameter :: RUNS = '/.dat/runs'

    type, public :: place_t
        character(len=:), allocatable :: root
        !! Local directory for transfers, used for remotes only.
        character(len=:), allocatable :: cache
        logical :: remote = .false.
    end type place_t

    public :: place_open, place_copy_in, place_store_files, place_store_record
    public :: place_read_record, place_restore_files, place_list_records
    public :: place_finish, write_text

contains

    subroutine place_open(place, error)
        type(place_t), intent(out) :: place
        character(len=:), allocatable, intent(out) :: error
        character(len=:), allocatable :: base
        integer :: colon, slash

        error = ''
        place%root = environment('DAT_DATA')
        if (len(place%root) == 0) place%root = '/proj/plasma'
        do while (len(place%root) > 1)
            if (place%root(len(place%root):) /= '/') exit
            place%root = place%root(:len(place%root) - 1)
        end do
        colon = index(place%root, ':')
        slash = index(place%root, '/')
        place%remote = colon > 0 .and. (slash == 0 .or. colon < slash)
        base = environment('XDG_CACHE_HOME')
        if (len(base) == 0) base = environment('HOME')//'/.cache'
        place%cache = base//'/dat'
        if (place%remote) return
        ! A missing storage is more often an unmounted disk than a new one.
        if (.not. proc_path_is_dir(place%root)) error = 'the storage '// &
            place%root//' does not exist (DAT_DATA)'
    end subroutine place_open

    function environment(name) result(value)
        character(len=*), intent(in) :: name
        character(len=:), allocatable :: value
        integer :: length, status

        call get_environment_variable(name, length=length, status=status)
        if (status /= 0) length = 0
        allocate (character(len=length) :: value)
        if (length > 0) call get_environment_variable(name, value)
    end function environment

    !! A remote name such as nextcloud: takes no slash before the first folder.
    function below(place, path) result(full)
        type(place_t), intent(in) :: place
        character(len=*), intent(in) :: path
        character(len=:), allocatable :: full

        full = place%root//path
        if (place%root(len(place%root):) == ':') full = place%root//path(2:)
    end function below

    !! Copy a plain directory of the storage into dest. A file that already
    !! exists in dest with another content is an error and stays unchanged.
    subroutine place_copy_in(place, path, dest, error)
        type(place_t), intent(in) :: place
        character(len=*), intent(in) :: path, dest
        character(len=:), allocatable, intent(out) :: error
        character(len=ARG_LEN) :: args(7)
        integer :: code

        args(1) = 'copy'
        args(2) = '--immutable'
        args(3) = '--checksum'
        args(4) = '--copy-links'
        args(5) = '--create-empty-src-dirs'
        args(6) = below(place, '/'//path)
        args(7) = dest
        call run_rclone(args, error, code)
        if (code == NO_DIRECTORY) error = 'no directory '//path//' in '//place%root
    end subroutine place_copy_in

    !! Store a directory. A remote is filled from a local store that stays in
    !! the cache after a failure, so that a repeated push can continue.
    subroutine place_store_files(place, run, dir, tree_id, n_files, error)
        type(place_t), intent(in) :: place
        character(len=*), intent(in) :: run, dir
        character(len=HASH_LEN), intent(out) :: tree_id
        integer, intent(out) :: n_files
        character(len=:), allocatable, intent(out) :: error
        integer :: i
        character(len=*), parameter :: KINDS(2) = ['/blobs', '/trees']
        character(len=ARG_LEN) :: args(5)

        tree_id = ''
        n_files = 0
        call make_store(place, run, error)
        if (len(error) > 0) return
        call tree_store(store_root(place, run), dir, tree_id, n_files, error)
        if (len(error) > 0 .or. .not. place%remote) return
        args(1) = 'mkdir'
        args(2) = below(place, RUNS)
        call run_rclone(args(:2), error)
        if (len(error) > 0) return
        do i = 1, size(KINDS)
            args(1) = 'copy'
            ! The name proves the content, so only an incomplete upload differs.
            args(2) = '--size-only'
            args(3) = '--exclude=.fx-*/**'
            args(4) = store_root(place, run)//KINDS(i)
            args(5) = below(place, STORE//KINDS(i))
            call run_rclone(args, error)
            if (len(error) > 0) return
        end do
    end subroutine place_store_files

    !! Publish a run record. It comes last, so that a listed run is complete.
    subroutine place_store_record(place, run, text, error)
        type(place_t), intent(in) :: place
        character(len=*), intent(in) :: run, text
        character(len=:), allocatable, intent(out) :: error
        type(immutable_store_t) :: files
        character(len=HASH_LEN) :: id
        character(len=:), allocatable :: draft
        character(len=ARG_LEN) :: args(4)
        integer :: ierr, cleanup
        logical :: used_clone

        error = ''
        call proc_tmpfile(store_root(place, run)//'/record-', draft)
        call write_text(draft, text, error)
        if (len(error) > 0) return
        if (place%remote) then
            args(1) = 'copyto'
            args(2) = '--immutable'
            args(3) = draft
            args(4) = below(place, RUNS//'/'//run//'.json')
            call run_rclone(args, error)
        else
            ! fx writes it completely to disk and never replaces a record.
            call immutable_store_init(files, store_root(place, run), ierr)
            if (ierr == IMMUTABLE_OK) call immutable_store_put_blob(files, draft, &
                id, ierr)
            if (ierr == IMMUTABLE_OK) call cache_ensure_dir(place%root//RUNS, ierr)
            if (ierr == IMMUTABLE_OK) call immutable_store_materialize_blob(files, &
                id, record_path(place, run), MODE_FILE, &
                IMMUTABLE_MATERIALIZE_COPY, used_clone, ierr)
            if (ierr /= IMMUTABLE_OK) error = 'cannot write the record '// &
                record_path(place, run)
        end if
        call cache_unlink(draft, cleanup)
    end subroutine place_store_record

    !! Read the record of a run. An absent record gives an empty text. After
    !! place_list_records all records are fetched already.
    subroutine place_read_record(place, run, text, error, fetched)
        type(place_t), intent(in) :: place
        character(len=*), intent(in) :: run
        character(len=:), allocatable, intent(out) :: text, error
        logical, intent(in), optional :: fetched
        logical :: fetch

        text = ''
        error = ''
        fetch = .true.
        if (present(fetched)) fetch = .not. fetched
        if (fetch) call fetch_records(place, run//'.json', error)
        if (len(error) > 0) return
        call read_record_file(record_path(place, run), text, error)
    end subroutine place_read_record

    !! The records of all runs, oldest first.
    subroutine place_list_records(place, names, n, error)
        type(place_t), intent(in) :: place
        character(len=:), allocatable, intent(out) :: names(:), error
        integer, intent(out) :: n
        character(len=:), allocatable :: files(:), name
        integer :: i, j, ierr, cut

        n = 0
        allocate (character(len=0) :: names(0))
        call fetch_records(place, '*.json', error)
        if (len(error) > 0) return
        if (.not. proc_path_is_dir(records_root(place))) return
        call proc_scan_files(records_root(place), files, n, ierr)
        if (ierr /= 0) then
            error = 'cannot read '//records_root(place)
            return
        end if
        deallocate (names)
        allocate (character(len=len(files)) :: names(n))
        n = 0
        do i = 1, size(names)
            name = trim(files(i)(index(files(i), '/', back=.true.) + 1:))
            cut = len(name) - len('.json')
            if (cut < 1) cycle
            if (name(cut + 1:) /= '.json') cycle
            name = name(:cut)
            j = n
            do while (j > 0)
                if (names(j) <= name) exit
                names(j + 1) = names(j)
                j = j - 1
            end do
            names(j + 1) = name
            n = n + 1
        end do
    end subroutine place_list_records

    subroutine place_restore_files(place, run, tree_id, dest, error)
        type(place_t), intent(in) :: place
        character(len=*), intent(in) :: run, tree_id, dest
        character(len=:), allocatable, intent(out) :: error

        error = ''
        if (place%remote) then
            call make_store(place, run, error)
            if (len(error) == 0) call fetch_files(place, run, tree_id, error)
            if (len(error) > 0) return
        end if
        call tree_restore(store_root(place, run), tree_id, dest, error)
    end subroutine place_restore_files

    !! Remove the local copy that served the transfer of a run.
    subroutine place_finish(place, run)
        type(place_t), intent(in) :: place
        character(len=*), intent(in) :: run
        character(len=:), allocatable :: error
        character(len=ARG_LEN) :: args(2)

        if (.not. place%remote) return
        args(1) = 'purge'
        args(2) = place%cache//'/transfer/'//run
        call run_rclone(args, error)
        if (len(error) > 0) print '(a)', 'Warning: temporary copy left in '// &
            trim(args(2))
    end subroutine place_finish

    !! Fetch a stored directory level by level: its lists of entries name the
    !! directories of the next level and the files.
    subroutine fetch_files(place, run, tree_id, error)
        type(place_t), intent(in) :: place
        character(len=*), intent(in) :: run, tree_id
        character(len=:), allocatable, intent(out) :: error
        type(immutable_tree_entry_t), allocatable :: entries(:)
        character(len=:), allocatable :: level, next, blobs, text
        integer :: at, i, n, ierr

        blobs = ''
        level = object_path('trees', tree_id)//new_line('a')
        do while (len(level) > 0)
            call fetch_objects(place, run, level, error)
            if (len(error) > 0) return
            next = ''
            at = 1
            do while (at < len(level))
                i = index(level(at:), new_line('a'))
                call proc_file_read(store_root(place, run)//'/'// &
                    level(at:at + i - 2), text, n, ierr)
                at = at + i
                if (ierr == 0) call immutable_manifest_parse(text, entries, ierr)
                if (ierr /= 0) then
                    error = 'a list of files is missing or damaged in '//place%root
                    return
                end if
                do i = 1, size(entries)
                    if (entries(i)%kind == IMMUTABLE_TREE) then
                        call add_line(next, object_path('trees', &
                            entries(i)%object_id))
                    else
                        blobs = blobs//object_path('blobs', &
                            entries(i)%object_id)//new_line('a')
                    end if
                end do
            end do
            level = next
        end do
        if (len(blobs) > 0) call fetch_objects(place, run, blobs, error)
    end subroutine fetch_files

    subroutine add_line(lines, line)
        character(len=:), allocatable, intent(inout) :: lines
        character(len=*), intent(in) :: line

        if (index(lines, line//new_line('a')) == 0) &
            lines = lines//line//new_line('a')
    end subroutine add_line

    subroutine fetch_objects(place, run, paths, error)
        type(place_t), intent(in) :: place
        character(len=*), intent(in) :: run, paths
        character(len=:), allocatable, intent(out) :: error
        character(len=:), allocatable :: list, path
        character(len=ARG_LEN) :: args(5)
        integer :: at, length, cleanup
        logical :: exists, ok

        call proc_tmpfile(store_root(place, run)//'/list-', list)
        call write_text(list, paths, error)
        if (len(error) > 0) return
        args(1) = 'copy'
        args(2) = '--size-only'
        args(3) = '--files-from-raw='//list
        args(4) = below(place, STORE)
        args(5) = store_root(place, run)
        call run_rclone(args, error)
        call cache_unlink(list, cleanup)
        if (len(error) > 0) return
        at = 1
        do while (at < len(paths))
            length = index(paths(at:), new_line('a')) - 1
            path = store_root(place, run)//'/'//paths(at:at + length - 1)
            at = at + length + 1
            inquire (file=path, exist=exists)
            ! rclone skips absent files silently. fx accepts read-only files only.
            ok = .false.
            if (exists) call make_read_only(path, ok)
            if (ok) cycle
            error = 'a file is missing in '//place%root//': '//path
            return
        end do
    end subroutine fetch_objects

    subroutine fetch_records(place, pattern, error)
        type(place_t), intent(in) :: place
        character(len=*), intent(in) :: pattern
        character(len=:), allocatable, intent(out) :: error
        character(len=ARG_LEN) :: args(4)
        integer :: ierr, code

        error = ''
        if (.not. place%remote) return
        call cache_ensure_dir(records_root(place), ierr)
        if (ierr /= 0) then
            error = 'cannot write '//records_root(place)
            return
        end if
        args(1) = 'sync'
        args(2) = '--include=/'//pattern
        args(3) = below(place, RUNS)
        args(4) = records_root(place)
        call run_rclone(args, error, code)
        if (code == NO_DIRECTORY) error = ''
    end subroutine fetch_records

    subroutine read_record_file(path, text, error)
        character(len=*), intent(in) :: path
        character(len=:), allocatable, intent(out) :: text, error
        integer :: n, ierr
        logical :: exists

        text = ''
        error = ''
        inquire (file=path, exist=exists)
        if (.not. exists) return
        call proc_file_read(path, text, n, ierr)
        if (ierr /= 0) error = 'cannot read '//path
    end subroutine read_record_file

    subroutine make_store(place, run, error)
        type(place_t), intent(in) :: place
        character(len=*), intent(in) :: run
        character(len=:), allocatable, intent(out) :: error
        type(immutable_store_t) :: files
        integer :: ierr

        error = ''
        call cache_ensure_dir(store_root(place, run), ierr)
        if (ierr == 0) call immutable_store_init(files, store_root(place, run), ierr)
        if (ierr /= 0) error = 'cannot write '//store_root(place, run)
    end subroutine make_store

    function store_root(place, run) result(path)
        type(place_t), intent(in) :: place
        character(len=*), intent(in) :: run
        character(len=:), allocatable :: path

        path = place%root//STORE
        if (place%remote) path = place%cache//'/transfer/'//run
    end function store_root

    function records_root(place) result(path)
        type(place_t), intent(in) :: place
        character(len=:), allocatable :: path
        integer :: i

        path = place%root//RUNS
        if (.not. place%remote) return
        path = place%root
        do i = 1, len(path)
            if (index('/:', path(i:i)) > 0) path(i:i) = '_'
        end do
        path = place%cache//'/runs/'//path
    end function records_root

    function record_path(place, run) result(path)
        type(place_t), intent(in) :: place
        character(len=*), intent(in) :: run
        character(len=:), allocatable :: path

        path = records_root(place)//'/'//run//'.json'
    end function record_path

    function object_path(kind, id) result(path)
        character(len=*), intent(in) :: kind, id
        character(len=:), allocatable :: path

        path = kind//'/sha256/'//id(1:2)//'/'//id
    end function object_path

    subroutine write_text(path, text, error)
        character(len=*), intent(in) :: path, text
        character(len=:), allocatable, intent(out) :: error
        integer :: ierr

        error = ''
        ierr = 1
        if (len(path) > 0) call proc_file_write(path, text, len(text), ierr)
        if (ierr /= 0) error = 'cannot write '//path
    end subroutine write_text

    subroutine run_rclone(args, error, exit_code)
        character(len=*), intent(in) :: args(:)
        character(len=:), allocatable, intent(out) :: error
        integer, intent(out), optional :: exit_code
        character(len=ARG_LEN) :: argv(size(args) + 1)
        type(proc_result_t) :: result

        error = ''
        argv(1) = 'rclone'
        argv(2:) = args
        call proc_exec(argv, size(argv), result)
        if (present(exit_code)) exit_code = result%exit_code
        if (result%exit_code == 0) return
        if (result%exit_code == 127) then
            error = 'rclone is not installed'
        else if (index(result%stderr_text, 'immutable file modified') > 0) then
            error = 'files that exist already differ and were not changed:'// &
                new_line('a')//trim(result%stderr_text)
        else
            error = 'rclone '//trim(args(1))//' failed:'//new_line('a')// &
                trim(result%stderr_text)
        end if
    end subroutine run_rclone

end module dat_place
