module dat_system
    use fortstd_status, only: status_t
    use fortstd_system, only: file_info_t, file_info, file_set_permissions, KIND_LINK
    implicit none
    private

    public :: is_link, make_read_only

contains

    logical function is_link(path)
        character(len=*), intent(in) :: path
        type(file_info_t) :: info
        type(status_t) :: status

        call file_info(path, info, status, follow=.false.)
        is_link = status%ok() .and. info%kind == KIND_LINK
    end function is_link

    subroutine make_read_only(path, ok)
        character(len=*), intent(in) :: path
        logical, intent(out) :: ok
        type(status_t) :: status

        call file_set_permissions(path, int(o'444'), status)
        ok = status%ok()
    end subroutine make_read_only

end module dat_system
